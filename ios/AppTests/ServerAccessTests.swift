import Foundation
import ShreddishCore
import Testing
@testable import Shreddish

/// Faux serveur : réponse (statut, corps) par chemin, requêtes gardées.
final class ServerStub: AITransport, @unchecked Sendable {
    private let lock = NSLock()
    private var responses: [String: [(Int, String)]]
    private(set) var requests: [URLRequest] = []

    init(_ responses: [String: [(Int, String)]]) { self.responses = responses }

    var paths: [String] { lock.withLock { requests.map { $0.url?.path ?? "" } } }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let path = request.url?.path ?? ""
        let response: (Int, String)? = lock.withLock {
            requests.append(request)
            guard var queue = responses[path], !queue.isEmpty else { return nil }
            let first = queue.removeFirst()
            responses[path] = queue.isEmpty ? [first] : queue
            return first
        }
        guard let (status, body) = response else { throw URLError(.notConnectedToInternet) }
        return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }
}

/// Apps branchées sur le serveur (spec 031) : ticket par action, appels IA par le proxy, codes d'invitation.
@MainActor
struct ServerAccessTests {
    let url = URL(string: "https://api.example.test")!
    static let installed = (201, #"{"install_id":"i","token":"tok"}"#)
    static let consumed = (200, #"{"kind":"week","limit":3,"used":1,"remaining":2,"ticket":{"id":"t-1","kind":"week","max_calls":150,"expires_at":"2026-12-04T10:15:00Z"}}"#)

    static func failure(_ code: String) -> String { #"{"error":{"code":"\#(code)","message":"…"}}"# }

    @Test func eachActionConsumesItsKindAndCallsTheProxyWithTheTicket() async throws {
        let stub = ServerStub([
            "/v1/installs": [Self.installed],
            "/v1/quota/consume": [Self.consumed],
            "/v1/ai/responses": [(200, #"{"status":"completed","output":[{"type":"message","content":[{"type":"output_text","text":"{}"}]}]}"#)],
        ])
        let server = ServerAccess(baseURL: url, transport: stub, tokens: InMemoryInstallTokenStore())
        let access = try await server.access(for: .week)
        let body = stub.requests.last?.httpBody.flatMap { try? JSONDecoder().decode([String: String].self, from: $0) }
        #expect(body == ["kind": "week"])
        _ = try await OpenAIClient(transport: stub).generate(
            kind: .week, instructions: "consignes de l'app", input: "{}", model: "m", access: access
        )
        let call = try #require(stub.requests.last)
        #expect(call.url?.path == "/v1/ai/responses")
        #expect(call.value(forHTTPHeaderField: "Authorization") == "Bearer tok")
        #expect(call.value(forHTTPHeaderField: "X-Shreddish-Ticket") == "t-1")
        #expect(stub.paths == ["/v1/installs", "/v1/quota/consume", "/v1/ai/responses"])
    }

    /// « Supprimer toutes mes données » (spec 032 S-10) : jeton effacé même hors réseau, aucun nouvel enregistrement.
    @Test func erasingDeletesTheInstallAndForgetsTheToken() async {
        let stub = ServerStub(["/v1/installs/me": [(204, "")]])
        let tokens = InMemoryInstallTokenStore(token: "tok")
        await ServerAccess(baseURL: url, transport: stub, tokens: tokens).eraseInstall()
        #expect(stub.requests.first?.httpMethod == "DELETE")
        #expect(stub.requests.first?.value(forHTTPHeaderField: "Authorization") == "Bearer tok")
        #expect(tokens.read() == nil)

        let offline = ServerStub([:])
        let stale = InMemoryInstallTokenStore(token: "tok")
        await ServerAccess(baseURL: url, transport: offline, tokens: stale).eraseInstall()
        #expect(stale.read() == nil)
        await ServerAccess(baseURL: url, transport: offline, tokens: stale).eraseInstall()
        #expect(offline.paths == ["/v1/installs/me"])
    }

    @Test func serverRefusalsAreReadable() async {
        let cases: [((Int, String), AIError)] = [
            ((402, Self.failure("subscription_required")), .accessRequired),
            ((429, Self.failure("quota_exceeded")), .quotaExceeded()),
            ((429, Self.failure("rate_limited")), .rateLimited),
            ((503, Self.failure("ai_unavailable")), .serviceUnavailable),
        ]
        for (response, expected) in cases {
            let stub = ServerStub(["/v1/installs": [Self.installed], "/v1/quota/consume": [response]])
            let server = ServerAccess(baseURL: url, transport: stub, tokens: InMemoryInstallTokenStore())
            await #expect(throws: expected) { try await server.access(for: .meal) }
        }
        #expect(ServerAccess.error(status: 504, body: nil) == .timeout)
        #expect(ServerAccess.error(status: 502, body: nil) == .server(status: 502))
        #expect(ServerAccess.error(status: 429, body: Data(Self.failure("ticket_exhausted").utf8)) == .serviceUnavailable)
        #expect(ServerAccess.error(status: 410, body: nil) == .serviceUnavailable)
        #expect(!AIError.serviceUnavailable.isRetryable)
    }

    /// Même table qu'Android (`BackendProtocolTest.serverErrorsMapToAIErrors`) ; quota : heure de remise à zéro.
    @Test func statusMappingMatchesAndroid() {
        let quota = #"{"error":{"code":"quota_exceeded","message":"…","details":{"kind":"week","limit":3,"used":3,"resets_at":"2026-12-05T00:00:00.123456Z"}}}"#
        #expect(ServerAccess.error(status: 429, body: Data(quota.utf8)) == .quotaExceeded(resetsAt: Date(timeIntervalSince1970: 1_796_428_800)))
        #expect(ServerAccess.error(status: 429, body: nil) == .rateLimited)
        #expect(ServerAccess.error(status: 429, body: Data("<html>".utf8)) == .rateLimited)
        #expect(ServerAccess.error(status: 403, body: nil) == .serviceUnavailable)
        #expect(ServerAccess.error(status: 403, body: Data(Self.failure("ticket_invalid").utf8)) == .serviceUnavailable)
        #expect(ServerAccess.error(status: 410, body: Data(Self.failure("ticket_expired").utf8)) == .serviceUnavailable)
        #expect(ServerAccess.error(status: 502, body: Data("<html>".utf8)) == .server(status: 502))
        #expect(ServerAccess.error(status: 503, body: Data(Self.failure("ai_unavailable").utf8)) == .serviceUnavailable)
        #expect(ServerAccess.error(status: 500, body: Data(Self.failure("internal").utf8)) == .server(status: 500))
        #expect(ServerAccess.error(status: 400, body: Data(Self.failure("invalid_request").utf8)) == .unexpected("invalid_request"))
    }

    @Test func revokedTokenRegistersAgainOnce() async throws {
        let stub = ServerStub(["/v1/installs": [Self.installed], "/v1/quota/consume": [(401, "{}"), Self.consumed]])
        let server = ServerAccess(baseURL: url, transport: stub, tokens: InMemoryInstallTokenStore(token: "old"))
        _ = try await server.access(for: .day)
        #expect(stub.paths == ["/v1/quota/consume", "/v1/installs", "/v1/quota/consume"])
    }

    /// Ouverture de l'app : appareil inconnu du serveur laissé inconnu, enregistré seulement à la première action IA.
    @Test func launchNeverRegistersTheDevice() async throws {
        let stub = ServerStub(["/v1/installs": [Self.installed], "/v1/installs/me": [(200, #"{"entitlement":"none","expires_at":null}"#)]])
        let server = ServerAccess(baseURL: url, transport: stub, tokens: InMemoryInstallTokenStore())
        #expect(try await server.accessUntil(registers: false) == nil)
        #expect(stub.paths.isEmpty)
        _ = try? await server.accessUntil(registers: true)
        #expect(stub.paths.first == "/v1/installs")
    }

    /// Génération coupée (app quittée) : reprise sur le même ticket, une seule fois, sans reprendre une unité de quota.
    @Test func interruptedActionReusesItsTicketOnce() async throws {
        let stub = ServerStub(["/v1/quota/consume": [Self.consumed]])
        let server = ServerAccess(baseURL: url, transport: stub, tokens: InMemoryInstallTokenStore(token: "tok"))
        func consumed() -> Int { stub.paths.filter { $0 == "/v1/quota/consume" }.count }
        _ = try await server.access(for: .week)
        await server.keepLastTicket()
        _ = try await server.access(for: .day)
        #expect(consumed() == 2)
        _ = try await server.access(for: .week)
        #expect(consumed() == 2)
        _ = try await server.access(for: .week)
        #expect(consumed() == 3)
    }

    @Test func inviteCodesActivateOrExplainWhy() async throws {
        let stub = ServerStub([
            "/v1/installs": [Self.installed],
            "/v1/invites/redeem": [
                (200, #"{"entitlement":"subscribed","expires_at":"2027-03-04T10:00:00.123456789Z"}"#),
                (400, Self.failure("invite_invalid")), (429, Self.failure("rate_limited")),
            ],
        ])
        let server = ServerAccess(baseURL: url, transport: stub, tokens: InMemoryInstallTokenStore())
        let until = try await server.redeem(code: "7k4p-q9xm-a2bc")
        #expect(until == ISO8601DateFormatter().date(from: "2027-03-04T10:00:00Z"))
        await #expect(throws: InviteError.invalid) { try await server.redeem(code: "x") }
        await #expect(throws: InviteError.tooManyAttempts) { try await server.redeem(code: "x") }
        let offline = ServerAccess(baseURL: url, transport: ServerStub([:]), tokens: InMemoryInstallTokenStore(token: "t"))
        await #expect(throws: InviteError.unreachable) { try await offline.redeem(code: "x") }
    }

    /// Abonné refusé par le serveur : preuve renvoyée, action relancée une seule fois, sinon le refus remonte.
    @Test func refusedSubscriberResendsTheProofAndRetriesOnce() async throws {
        let model = AppModel(
            clock: SystemClock(), keyStore: InMemoryKeyStore(key: nil), transport: UITestAITransport(), isUITest: true,
            server: ServerAccess(baseURL: url, transport: ServerStub([:]), tokens: InMemoryInstallTokenStore())
        )
        var calls = 0, proofs = 0
        let done = try await model.withProof(resend: { proofs += 1; return true }) { () async throws(AIError) -> Int in
            calls += 1
            if calls == 1 { throw .accessRequired }
            return calls
        }
        #expect(done == 2 && proofs == 1)
        for (accepted, expected) in [(true, 2), (false, 1)] {
            calls = 0
            await #expect(throws: AIError.accessRequired) {
                try await model.withProof(resend: { accepted }) { () async throws(AIError) in
                    calls += 1
                    throw .accessRequired
                }
            }
            #expect(calls == expected)
        }
        calls = 0
        proofs = 0
        await #expect(throws: AIError.timeout) {
            try await model.withProof(resend: { proofs += 1; return true }) { () async throws(AIError) in
                calls += 1
                throw .timeout
            }
        }
        #expect(calls == 1 && proofs == 0)
    }

    /// « Signaler ce repas » (spec 032) : motif et contenu du repas, sans commentaire vide.
    @Test func reportsSendTheReasonAndTheMealOnly() async {
        let stub = ServerStub(["/v1/ai/reports": [(201, ""), (429, Self.failure("rate_limited"))]])
        let server = ServerAccess(baseURL: url, transport: stub, tokens: InMemoryInstallTokenStore(token: "tok"))
        #expect(await server.report(reason: "allergen", content: "Riz au thon", comment: "  "))
        let body = stub.requests.last?.httpBody.flatMap { try? JSONDecoder().decode([String: String].self, from: $0) }
        #expect(body == ["reason": "allergen", "content": "Riz au thon"])
        #expect(await !server.report(reason: "other", content: "Riz", comment: "x"))
    }

    /// Serveur configuré : jamais la clé du build ; code actif = accès même sans abonnement.
    @Test func serverModeIgnoresTheKeyAndInvitesOpenAccess() {
        let server = ServerAccess(baseURL: url, transport: ServerStub([:]), tokens: InMemoryInstallTokenStore())
        let model = AppModel(
            clock: SystemClock(), keyStore: InMemoryKeyStore(key: nil), transport: UITestAITransport(), isUITest: true,
            server: server
        )
        #expect(model.access is ServerAccess)
        #expect(model.hasAPIKey)
        let defaults = UserDefaults(suiteName: "server-access-\(UUID().uuidString)")!
        let store = SubscriptionStore(enforced: true, defaults: defaults)
        #expect(!store.hasAccess)
        store.setServerAccess(until: .now.addingTimeInterval(86_400))
        #expect(store.hasAccess)
        #expect(SubscriptionStore(enforced: true, defaults: defaults).hasAccess)
        store.setServerAccess(until: .now.addingTimeInterval(-60))
        #expect(!store.hasAccess)
    }
}

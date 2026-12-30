import DeviceCheck
import Foundation
import ShreddishCore
import Testing
@testable import Shreddish

/// Appareil de test : clés numérotées, signatures lisibles (`clé|compteur`), pannes programmées.
private final class FakeDevice: AppAttesting, @unchecked Sendable {
    private let lock = NSLock()
    private var keys = 0, counter = 0
    private var attestErrors: [DCError.Code]
    private(set) var attested: [String] = []
    var signError: DCError.Code?
    let isSupported: Bool

    init(isSupported: Bool = true, attestErrors: [DCError.Code] = []) {
        self.isSupported = isSupported
        self.attestErrors = attestErrors
    }

    func generateKey() async throws -> String { lock.withLock { keys += 1; return "key\(keys)" } }
    func attest(_ keyID: String, hash: Data) async throws -> Data {
        try lock.withLock {
            attested.append(keyID)
            if !attestErrors.isEmpty { throw DCError(attestErrors.removeFirst()) }
            return Data("attestation".utf8)
        }
    }
    func sign(_ keyID: String, hash: Data) async throws -> Data {
        try lock.withLock {
            if let signError { self.signError = nil; throw DCError(signError) }
            counter += 1
            return Data("\(keyID)|\(counter)".utf8)
        }
    }
}

/// App Attest côté app (spec 038) : rien sans demande du serveur, une clé, puis une signature par action.
@MainActor
struct AppAttestTests {
    private let url = URL(string: "https://api.example.test")!
    private static let required = (403, ServerAccessTests.failure("attestation_required"))
    private static let challenge = (200, #"{"challenge":"AAECAw=="}"#)

    private func server(_ stub: ServerStub, _ device: FakeDevice, key: String? = nil) -> (ServerAccess, InMemoryInstallTokenStore) {
        let keys = InMemoryInstallTokenStore(token: key)
        let attestor = AppAttestor(device: device, keys: keys)
        return (ServerAccess(baseURL: url, transport: stub, tokens: InMemoryInstallTokenStore(token: "tok"), attestor: attestor), keys)
    }

    private func signatures(_ stub: ServerStub) -> [String?] {
        stub.requests.filter { $0.url?.path == "/v1/quota/consume" }.map { request in
            request.value(forHTTPHeaderField: "X-Shreddish-Assertion").flatMap { Data(base64Encoded: $0) }.map { String(decoding: $0, as: UTF8.self) }
        }
    }

    @Test func nothingHappensUntilTheServerAsks() async throws {
        let stub = ServerStub(["/v1/quota/consume": [ServerAccessTests.consumed]]), device = FakeDevice()
        let (access, keys) = server(stub, device)
        _ = try await access.access(for: .week)
        #expect(stub.paths == ["/v1/quota/consume"])
        #expect(signatures(stub) == [nil])
        #expect(keys.read() == nil && device.attested.isEmpty)
    }

    @Test func attestsOnceThenSignsEveryAction() async throws {
        let stub = ServerStub([
            "/v1/quota/consume": [Self.required, ServerAccessTests.consumed],
            "/v1/attest/challenge": [Self.challenge], "/v1/attest": [(204, "")],
        ])
        let device = FakeDevice(), (access, keys) = server(stub, device)
        _ = try await access.access(for: .week)
        _ = try await access.access(for: .meal)
        #expect(stub.paths == ["/v1/quota/consume", "/v1/attest/challenge", "/v1/attest", "/v1/quota/consume", "/v1/quota/consume"])
        #expect(signatures(stub) == [nil, "key1|1", "key1|2"])
        #expect(keys.read() == "key1")
    }

    /// Recettes lancées ensemble : une seule clé, signatures envoyées dans l'ordre du compteur.
    @Test func parallelActionsShareOneKeyInOrder() async throws {
        let stub = ServerStub([
            "/v1/quota/consume": Array(repeating: Self.required, count: 4) + [ServerAccessTests.consumed],
            "/v1/attest/challenge": [Self.challenge], "/v1/attest": [(204, "")],
        ])
        let device = FakeDevice(), (access, _) = server(stub, device)
        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<4 { group.addTask { _ = try await access.access(for: .recipe) } }
            try await group.waitForAll()
        }
        #expect(device.attested == ["key1"])
        #expect(signatures(stub).compactMap(\.self) == (1...4).map { "key1|\($0)" })
    }

    /// Réinstallation ou nouvel iPhone : identifiant gardé, clé perdue ; clé neuve, action aboutie.
    @Test func lostKeyIsReplaced() async throws {
        let stub = ServerStub([
            "/v1/quota/consume": [Self.required, ServerAccessTests.consumed],
            "/v1/attest/challenge": [Self.challenge], "/v1/attest": [(204, "")],
        ])
        let device = FakeDevice()
        device.signError = .invalidKey
        let (access, keys) = server(stub, device, key: "old")
        _ = try await access.access(for: .day)
        #expect(keys.read() == "key1")
        #expect(signatures(stub) == [nil, "key1|1"])
    }

    /// Service d'Apple en panne : même clé au nouvel essai ; autre erreur : clé neuve.
    @Test func applesOutageKeepsTheKeyForLater() async throws {
        let stub = ServerStub([
            "/v1/quota/consume": [Self.required], "/v1/attest/challenge": [Self.challenge], "/v1/attest": [(204, "")],
        ])
        let device = FakeDevice(attestErrors: [.serverUnavailable, .invalidInput]), (access, keys) = server(stub, device)
        for _ in 0..<3 { await #expect(throws: AIError.serviceUnavailable) { try await access.access(for: .week) } }
        #expect(device.attested == ["key1", "key1", "key2"])
        #expect(keys.read() == "key2")
    }

    @Test func refusalStopsAfterOneNewKey() async {
        let stub = ServerStub([
            "/v1/quota/consume": [Self.required], "/v1/attest/challenge": [Self.challenge], "/v1/attest": [Self.required],
        ])
        let device = FakeDevice(), (access, keys) = server(stub, device)
        await #expect(throws: AIError.serviceUnavailable) { try await access.access(for: .week) }
        #expect(device.attested.count == 1 && keys.read() == nil)

        let simulator = ServerStub(["/v1/quota/consume": [Self.required]])
        let (unsupported, _) = server(simulator, FakeDevice(isSupported: false))
        await #expect(throws: AIError.serviceUnavailable) { try await unsupported.access(for: .week) }
        #expect(simulator.paths == ["/v1/quota/consume"])
    }

    @Test func erasingForgetsTheKey() async {
        let (access, keys) = server(ServerStub(["/v1/installs/me": [(204, "")]]), FakeDevice(), key: "key1")
        await access.eraseInstall()
        #expect(keys.read() == nil)
    }

    /// Octets signés identiques à ceux du serveur (`attest::client_data`, même exemple dans ses tests).
    @Test func signedBytesMatchTheServer() {
        let data = AppAttestor.clientData(kind: "meal", token: "tok")
        #expect(String(decoding: data, as: UTF8.self)
            == "/v1/quota/consume\nmeal\n1a7674eb4ee78df7e1ac439a93c3fa8e3c945784d4dec9fd8e3011738b2f1d62")
    }
}

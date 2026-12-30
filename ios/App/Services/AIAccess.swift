import Foundation
import ShreddishCore

/// Droit d'appeler l'IA pour une action (spec 031 FR-3109) : clé du build (développement, sans serveur) ou ticket
/// du serveur (quota consommé pour l'action).
enum AIAccess: Sendable {
    case key(String)
    case ticket(ServerTicket)
}

/// Ticket d'appels du serveur : proxy `/v1/ai/responses`, jeton de l'installation, ticket de l'action.
struct ServerTicket: Sendable {
    let baseURL: URL
    let installToken: String
    let id: String
}

/// Type d'action IA côté serveur : quota et ticket (spec 022 FR-2204, spec 023 FR-2303).
enum AIActionKind: String, Sendable {
    /// Semaine générée (et ses brouillons de repas, correspondances Ciqual).
    case week
    /// Jour régénéré.
    case day
    /// Repas remplacé, coût réduit.
    case meal
    /// Recette ou déroulé de batch cooking : un ticket chacun.
    case recipe
}

/// Fournit l'accès à l'IA pour une action.
protocol AIAccessProvider: Sendable {
    /// Accès possible sans réseau (clé présente, ou serveur configuré).
    var isConfigured: Bool { get }
    func access(for kind: AIActionKind) async throws(AIError) -> AIAccess
}

/// Clé du build (spec 009) : sans serveur, développement seulement.
struct KeyAccess: AIAccessProvider {
    let keyStore: any APIKeyStore

    var isConfigured: Bool { keyStore.read() != nil }

    func access(for kind: AIActionKind) async throws(AIError) -> AIAccess {
        guard let key = keyStore.read() else { throw .missingKey }
        return .key(key)
    }
}

/// Serveur Shreddish (spec 031) : installation enregistrée, quota consommé par action, ticket d'appels, code
/// d'invitation. Jeton partagé avec la synchro d'abonnement (`EntitlementSync`) : une installation par appareil.
actor ServerAccess: AIAccessProvider {
    let baseURL: URL
    private let transport: any AITransport
    private let tokens: any InstallTokenStore
    private let attestor: AppAttestor
    /// Dernier ticket d'une action (recettes exclues), repris si l'action a été coupée avant la réponse.
    private var last: (kind: AIActionKind, ticket: ServerTicket, at: Date)?
    private var kept: (kind: AIActionKind, ticket: ServerTicket, at: Date)?

    init(baseURL: URL, transport: any AITransport, tokens: any InstallTokenStore, attestor: AppAttestor = AppAttestor()) {
        self.attestor = attestor
        self.baseURL = baseURL
        self.transport = transport
        self.tokens = tokens
    }

    /// Serveur du build (`ShreddishBackendURL`), `nil` si absent : mode clé. HTTPS hors Debug.
    static func live(bundle: Bundle = .main) -> ServerAccess? {
        let raw = (bundle.object(forInfoDictionaryKey: "ShreddishBackendURL") as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !raw.isEmpty, !raw.hasPrefix("$("), let url = URL(string: raw), url.host != nil else { return nil }
        #if !DEBUG
        guard url.scheme == "https" else { return nil }
        #endif
        return ServerAccess(baseURL: url, transport: URLSessionTransport(timeout: 30), tokens: KeychainInstallTokenStore())
    }

    nonisolated var isConfigured: Bool { true }

    /// Action coupée par le réseau ou par iOS : la prochaine du même type reprend son ticket, sans reprendre une unité
    /// du quota du jour. Une seule fois, et avant son expiration (15 min).
    func keepLastTicket() {
        kept = last
        last = nil
    }

    func access(for kind: AIActionKind) async throws(AIError) -> AIAccess {
        if let kept, kept.kind == kind {
            self.kept = nil
            if Date.now.timeIntervalSince(kept.at) < 13 * 60 { return .ticket(kept.ticket) }
        }
        let (status, data, token) = try await consume(kind)
        guard (200..<300).contains(status) else { throw Self.error(status: status, body: data) }
        guard let consumed = try? JSONDecoder().decode(Consumed.self, from: data) else {
            throw .unexpected("Réponse du serveur illisible")
        }
        let ticket = ServerTicket(baseURL: baseURL, installToken: token, id: consumed.ticket.id)
        if kind != .recipe { last = (kind, ticket, .now) }
        return .ticket(ticket)
    }

    /// Quota consommé ; signature App Attest dès que le serveur la demande (spec 038), une clé neuve au plus par action.
    private func consume(_ kind: AIActionKind) async throws(AIError) -> (Int, Data, String) {
        if await !attestor.hasKey {
            let result = try await authorized("v1/quota/consume", body: ["kind": kind.rawValue])
            guard Self.needsAttestation(result) else { return result }
        }
        guard attestor.isSupported else { throw .serviceUnavailable }
        return try await attestor.exclusive { () async throws(AIError) -> (Int, Data, String) in
            if await self.attestor.hasKey {
                let result = try await self.authorized("v1/quota/consume", body: ["kind": kind.rawValue], signed: kind)
                guard Self.needsAttestation(result) else { return result }
            }
            try await self.attest()
            return try await self.authorized("v1/quota/consume", body: ["kind": kind.rawValue], signed: kind)
        }
    }

    private static func needsAttestation(_ result: (Int, Data, String)) -> Bool {
        result.0 == 403 && (try? JSONDecoder().decode(ErrorBody.self, from: result.1))?.error.code == "attestation_required"
    }

    /// Clé neuve attestée auprès du serveur : défi, attestation d'Apple, enregistrement.
    private func attest() async throws(AIError) {
        let (status, data, _) = try await authorized("v1/attest/challenge", body: [:])
        guard status == 200, let text = try? JSONDecoder().decode(Challenge.self, from: data).challenge,
              let challenge = Data(base64Encoded: text) else { throw Self.error(status: status, body: data) }
        let (keyID, object) = try await attestor.attestation(challenge: challenge)
        let sent = try await authorized("v1/attest", body: ["key_id": keyID, "attestation": object.base64EncodedString()])
        guard sent.0 == 204 else { throw Self.error(status: sent.0, body: sent.1) }
        await attestor.accepted(keyID)
    }

    #if DEBUG
    /// Fin d'accès après activation d'un code (FR-3103) : build de dev seulement, absent du binaire Release (spec 032).
    func redeem(code: String) async throws(InviteError) -> Date {
        let result: (Int, Data, String)
        do {
            result = try await authorized("v1/invites/redeem", body: ["code": code])
        } catch {
            throw .unreachable
        }
        switch result.0 {
        case 200..<300:
            guard let redeemed = try? Self.decoder.decode(Redeemed.self, from: result.1) else { throw .unreachable }
            return redeemed.expiresAt
        case 429: throw .tooManyAttempts
        case 400: throw .invalid
        default: throw .unreachable
        }
    }
    #endif

    /// Repas de l'IA signalé pour vérification (spec 032) ; vrai si le serveur l'a reçu.
    func report(reason: String, content: String, comment: String) async -> Bool {
        var body = ["reason": reason, "content": String(content.prefix(4000))]
        let comment = comment.trimmingCharacters(in: .whitespacesAndNewlines)
        if !comment.isEmpty { body["comment"] = String(comment.prefix(500)) }
        guard let (status, _, _) = try? await authorized("v1/ai/reports", body: body) else { return false }
        return status == 201
    }

    /// Fin de l'accès actuel (abonnement ou code), `nil` sans accès ; erreur hors réseau. `registers` faux : appareil
    /// inconnu du serveur laissé inconnu (rien n'est envoyé avant une action de l'utilisateur).
    func accessUntil(registers: Bool = true) async throws(AIError) -> Date? {
        if !registers, tokens.read() == nil { return nil }
        let result = try await authorized("v1/quota", method: "GET", body: nil)
        guard (200..<300).contains(result.0), let snapshot = try? Self.decoder.decode(Snapshot.self, from: result.1) else {
            throw .serviceUnavailable
        }
        return snapshot.entitlement == "subscribed" ? snapshot.expiresAt : nil
    }

    /// « Supprimer toutes mes données » (spec 032 S-10) : jeton effacé de l'appareil d'abord, puis installation
    /// supprimée sur le serveur, au mieux. Hors réseau ou serveur en panne : rien de plus, l'installation sans
    /// jeton part avec la purge du serveur (spec 028 FR-2815).
    func eraseInstall() async {
        await attestor.forget()
        last = nil
        kept = nil
        guard let token = tokens.read() else { return }
        tokens.delete()
        var request = URLRequest(url: baseURL.appending(path: "v1/installs/me"))
        request.httpMethod = "DELETE"
        request.timeoutInterval = 15
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        _ = try? await transport.send(request)
    }

    // MARK: - Transport

    /// Requête authentifiée ; jeton refusé (base remise à zéro, révocation) : nouvelle installation, une fois.
    private func authorized(
        _ path: String, method: String = "POST", body: [String: String]?, signed kind: AIActionKind? = nil
    ) async throws(AIError) -> (Int, Data, String) {
        var refused: String?
        for attempt in 0..<2 {
            let token = try await token(refused: refused)
            var assertion: String?
            if let kind { assertion = await attestor.assertion(kind: kind.rawValue, token: token) }
            let (status, data) = try await send(path, method: method, token: token, body: body, assertion: assertion)
            if status == 401, attempt == 0 {
                refused = token
                continue
            }
            return (status, data, token)
        }
        throw .accessRequired
    }

    /// Relu après l'enregistrement : `EntitlementSync` a pu en créer un entre-temps, un seul est gardé.
    private func token(refused: String?) async throws(AIError) -> String {
        if let token = tokens.read(), token != refused { return token }
        let (status, data) = try await send("v1/installs", method: "POST", token: nil, body: ["platform": "ios"])
        guard status == 201, let registered = try? JSONDecoder().decode(Registered.self, from: data) else {
            throw Self.error(status: status, body: data)
        }
        if let token = tokens.read(), token != refused { return token }
        tokens.write(registered.token)
        return registered.token
    }

    private func send(
        _ path: String, method: String, token: String?, body: [String: String]?, assertion: String? = nil
    ) async throws(AIError) -> (Int, Data) {
        var request = URLRequest(url: baseURL.appending(path: path))
        request.httpMethod = method
        request.timeoutInterval = 30
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let assertion { request.setValue(assertion, forHTTPHeaderField: "X-Shreddish-Assertion") }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try? JSONEncoder().encode(body)
        }
        do {
            let (data, response) = try await transport.send(request)
            return (response.statusCode, data)
        } catch let error as URLError {
            throw OpenAIClient.map(error)
        } catch is CancellationError {
            throw .cancelled
        } catch {
            throw .unexpected(error.localizedDescription)
        }
    }

    /// Refus du serveur traduit (FR-3110) : code d'erreur du corps `{"error": {"code"}}`. Même table qu'Android
    /// (`BackendProtocol.check`) : le code l'emporte, le statut seul sinon (proxy en panne, corps illisible).
    static func error(status: Int, body: Data?) -> AIError {
        let detail = body.flatMap { try? JSONDecoder().decode(ErrorBody.self, from: $0) }?.error
        switch (status, detail?.code) {
        case (402, _), (_, "subscription_required"): return .accessRequired
        case (_, "quota_exceeded"): return .quotaExceeded(resetsAt: detail?.details?.resetsAt.flatMap(date))
        case (_, "rate_limited"): return .rateLimited
        case (504, _), (_, "upstream_timeout"): return .timeout
        // Ticket refusé, périmé ou épuisé : l'action s'arrête, la suivante en reçoit un neuf.
        case (_, "ticket_invalid"), (_, "ticket_expired"), (_, "ticket_exhausted"): return .serviceUnavailable
        // OpenAI en erreur : nouvel essai utile (Android : `Unavailable(502)`).
        case (502, _): return .server(status: status)
        // Service coupé, jeton refusé : aucun nouvel essai utile.
        case (503, _), (401, _), (403, _), (410, _): return .serviceUnavailable
        // 429 sans code connu (limiteur devant le serveur) : trop de demandes.
        case (429, _): return .rateLimited
        case (500..., _): return .server(status: status)
        // Détail pour les journaux seulement (`AIError.userMessage` ne l'affiche pas).
        default: return .unexpected(detail?.code ?? "HTTP \(status)")
        }
    }

    /// Date du serveur, fractions de seconde ignorées.
    private static func date(_ text: String) -> Date? {
        ISO8601DateFormatter().date(from: text.replacingOccurrences(of: #"\.\d+"#, with: "", options: .regularExpression))
    }

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            // Fractions de seconde du serveur (jusqu'à 9 chiffres) ignorées : la minute suffit.
            let text = try decoder.singleValueContainer().decode(String.self)
                .replacingOccurrences(of: #"\.\d+"#, with: "", options: .regularExpression)
            if let date = ISO8601DateFormatter().date(from: text) { return date }
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: text))
        }
        return decoder
    }()

    private struct Registered: Decodable { let token: String }
    private struct Challenge: Decodable { let challenge: String }
    private struct Consumed: Decodable {
        struct Ticket: Decodable { let id: String }
        let ticket: Ticket
    }
    #if DEBUG
    private struct Redeemed: Decodable {
        let expiresAt: Date
        enum CodingKeys: String, CodingKey { case expiresAt = "expires_at" }
    }
    #endif
    private struct Snapshot: Decodable {
        let entitlement: String
        let expiresAt: Date?
        enum CodingKeys: String, CodingKey { case entitlement, expiresAt = "expires_at" }
    }
    private struct ErrorBody: Decodable {
        struct Detail: Decodable {
            let code: String
            let details: Details?
        }
        /// Quota atteint : remise à zéro (FR-3110).
        struct Details: Decodable {
            let resetsAt: String?
            enum CodingKeys: String, CodingKey { case resetsAt = "resets_at" }
        }
        let error: Detail
    }
}

#if DEBUG
/// Échec de l'activation d'un code d'invitation (FR-3110).
enum InviteError: Error, Equatable {
    case invalid
    case tooManyAttempts
    case unreachable

    var message: String {
        switch self {
        case .invalid: String(localized: "Code invalide ou déjà utilisé.")
        case .tooManyAttempts: String(localized: "Trop de tentatives : réessaie dans une heure.")
        case .unreachable: String(localized: "Connexion impossible : réessaie plus tard.")
        }
    }
}
#endif

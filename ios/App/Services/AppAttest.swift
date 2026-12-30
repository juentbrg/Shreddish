import CryptoKit
import DeviceCheck
import Foundation
import Security
import ShreddishCore

/// Clés App Attest de l'appareil (spec 038). Protocole : le simulateur n'en a pas.
protocol AppAttesting: Sendable {
    var isSupported: Bool { get }
    func generateKey() async throws -> String
    func attest(_ keyID: String, hash: Data) async throws -> Data
    func sign(_ keyID: String, hash: Data) async throws -> Data
}

struct DeviceAttest: AppAttesting {
    var isSupported: Bool { DCAppAttestService.shared.isSupported }
    func generateKey() async throws -> String { try await DCAppAttestService.shared.generateKey() }
    func attest(_ keyID: String, hash: Data) async throws -> Data {
        try await DCAppAttestService.shared.attestKey(keyID, clientDataHash: hash)
    }
    func sign(_ keyID: String, hash: Data) async throws -> Data {
        try await DCAppAttestService.shared.generateAssertion(keyID, clientDataHash: hash)
    }
}

/// Identifiant de la clé acceptée par le serveur, gardé comme le jeton d'installation.
struct KeychainAttestKeyStore: InstallTokenStore {
    private let item = KeychainInstallTokenStore(account: "attest-key")
    func read() -> String? { item.read() }
    func write(_ token: String) { item.write(token) }
    func delete() { item.delete() }
}

/// Preuve que l'action vient de l'app publiée : clé attestée une fois auprès du serveur, puis une signature par action.
/// Rien tant que le serveur ne le demande pas (`attestation_required`).
actor AppAttestor {
    private let device: any AppAttesting
    private let keys: any InstallTokenStore
    /// Clé générée dont l'attestation a échoué faute de service d'Apple : à réessayer telle quelle.
    private var pending: String?
    private var isBusy = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    init(device: any AppAttesting = DeviceAttest(), keys: any InstallTokenStore = KeychainAttestKeyStore()) {
        self.device = device
        self.keys = keys
    }

    nonisolated var isSupported: Bool { device.isSupported }

    var hasKey: Bool { keys.read() != nil }

    /// Une action signée à la fois : le serveur n'accepte qu'un compteur croissant, les recettes partent à plusieurs.
    func exclusive<T: Sendable>(_ work: @Sendable () async throws(AIError) -> T) async throws(AIError) -> T {
        if isBusy { await withCheckedContinuation { waiting.append($0) } }
        isBusy = true
        defer {
            if waiting.isEmpty { isBusy = false } else { waiting.removeFirst().resume() }
        }
        return try await work()
    }

    /// Signature de l'action, `nil` sans clé utilisable (clé perdue après réinstallation ou changement d'appareil).
    func assertion(kind: String, token: String) async -> String? {
        guard let key = keys.read() else { return nil }
        do {
            return try await device.sign(key, hash: Self.hash(Self.clientData(kind: kind, token: token))).base64EncodedString()
        } catch {
            if (error as? DCError)?.code == .invalidKey { keys.delete() }
            return nil
        }
    }

    /// Clé neuve attestée : identifiant et attestation à envoyer au serveur.
    func attestation(challenge: Data) async throws(AIError) -> (keyID: String, object: Data) {
        do {
            let key: String
            if let pending { key = pending } else { key = try await device.generateKey() }
            pending = key
            let object = try await device.attest(key, hash: Self.hash(challenge))
            pending = nil
            return (key, object)
        } catch {
            // Service d'Apple indisponible : même clé plus tard ; toute autre erreur : clé abandonnée.
            if (error as? DCError)?.code != .serverUnavailable { pending = nil }
            throw .serviceUnavailable
        }
    }

    func accepted(_ keyID: String) { keys.write(keyID) }

    func forget() {
        keys.delete()
        pending = nil
    }

    /// Mêmes octets que `client_data` du serveur : route, type d'action, empreinte du jeton.
    static func clientData(kind: String, token: String) -> Data {
        let digest = SHA256.hash(data: Data(token.utf8)).map { String(format: "%02x", $0) }.joined()
        return Data("/v1/quota/consume\n\(kind)\n\(digest)".utf8)
    }

    private static func hash(_ data: Data) -> Data { Data(SHA256.hash(data: data)) }
}

import CryptoKit
import Foundation
import Security

/// Preuve d'achat envoyée au backend (spec 028 FR-2802) : l'installation devient abonnée côté serveur, le
/// back-office la voit. Coupé tant que `BACKEND_URL` n'est pas défini au build (backend pas encore déployé).
/// Silencieux : réseau absent, serveur en panne ou limite atteinte, l'envoi repart au prochain lancement ou
/// au prochain achat ; jamais d'effet sur l'accès, décidé par StoreKit sur l'appareil.
actor EntitlementSync {
    private let baseURL: URL
    private let transport: any AITransport
    private let tokens: any InstallTokenStore
    private let defaults: UserDefaults
    static let lastSentKey = "backendLastSentTransaction"

    /// `defaultsSuite` : réglages isolés (tests) ; `nil` : réglages de l'app.
    init(baseURL: URL, transport: any AITransport, tokens: any InstallTokenStore, defaultsSuite: String? = nil) {
        self.baseURL = baseURL
        self.transport = transport
        self.tokens = tokens
        defaults = defaultsSuite.flatMap(UserDefaults.init(suiteName:)) ?? .standard
    }

    /// Backend du build (`ShreddishBackendURL`), `nil` si absent : synchronisation coupée.
    static func live(bundle: Bundle = .main) -> EntitlementSync? {
        let raw = (bundle.object(forInfoDictionaryKey: "ShreddishBackendURL") as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !raw.isEmpty, !raw.hasPrefix("$("), let url = URL(string: raw), url.host != nil else { return nil }
        #if !DEBUG
        guard url.scheme == "https" else { return nil } // HTTP seulement en Debug, serveur du Mac
        #endif
        return EntitlementSync(baseURL: url, transport: URLSessionTransport(), tokens: KeychainInstallTokenStore())
    }

    /// Transaction signée par Apple (`jwsRepresentation`), envoyée une fois par installation et par transaction.
    /// Repère lié au jeton : les préférences suivent une sauvegarde sur un nouvel iPhone, pas le jeton (trousseau de
    /// l'appareil) ; la preuve repart alors. `force` : le serveur refuse l'IA alors que l'abonnement est actif.
    @discardableResult
    func send(jws: String, transactionID: UInt64, force: Bool = false) async -> Bool {
        if !force, let token = tokens.read(),
           defaults.string(forKey: Self.lastSentKey) == Self.marker(token: token, transactionID: transactionID) {
            return true
        }
        var refused: String?
        for _ in 0..<2 {
            guard let token = await token(refused: refused) else { return false }
            switch await post("v1/entitlements/verify", token: token, body: ["proof": jws]) {
            case let .some((status, _)) where (200..<300).contains(status):
                defaults.set(Self.marker(token: token, transactionID: transactionID), forKey: Self.lastSentKey)
                return true
            case let .some((401, _)):
                refused = token // jeton révoqué ou base remise à zéro : nouvelle installation, une fois
            default:
                return false
            }
        }
        return false
    }

    /// Empreinte du jeton, jamais le jeton lui-même dans les préférences.
    static func marker(token: String, transactionID: UInt64) -> String {
        let digest = SHA256.hash(data: Data(token.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
        return "\(digest):\(transactionID)"
    }

    /// `refused` : jeton que le serveur vient de refuser. Relu après l'enregistrement : `ServerAccess` a pu en créer un
    /// entre-temps, un seul est gardé.
    private func token(refused: String?) async -> String? {
        if let token = tokens.read(), token != refused { return token }
        guard let (status, data) = await post("v1/installs", token: nil, body: nil), status == 201,
              let registered = try? JSONDecoder().decode(Registered.self, from: data) else { return nil }
        if let token = tokens.read(), token != refused { return token }
        tokens.write(registered.token)
        return registered.token
    }

    private func post(_ path: String, token: String?, body: [String: String]?) async -> (Int, Data)? {
        var request = URLRequest(url: baseURL.appending(path: path))
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try? JSONEncoder().encode(body)
        }
        guard let (data, response) = try? await transport.send(request) else { return nil }
        return (response.statusCode, data)
    }

    private struct Registered: Decodable {
        let token: String
    }
}

/// Jeton porteur de l'installation auprès du backend (spec 022 FR-2201).
protocol InstallTokenStore: Sendable {
    func read() -> String?
    func write(_ token: String)
    /// « Supprimer toutes mes données » (spec 032 S-10).
    func delete()
}

/// Trousseau, appareil seulement (jamais sauvegardé ni synchronisé : une installation = un appareil).
struct KeychainInstallTokenStore: InstallTokenStore {
    var account = "install-token"

    private var query: [String: Any] { [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "app.shreddish.backend",
        kSecAttrAccount as String: account,
    ] }

    func read() -> String? {
        var lookup = query
        lookup[kSecReturnData as String] = true
        lookup[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(lookup as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func write(_ token: String) {
        SecItemDelete(query as CFDictionary)
        var item = query
        item[kSecValueData as String] = Data(token.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(item as CFDictionary, nil)
    }

    func delete() {
        SecItemDelete(query as CFDictionary)
    }
}

/// Tests.
final class InMemoryInstallTokenStore: InstallTokenStore, @unchecked Sendable {
    private let lock = NSLock()
    private var token: String?

    init(token: String? = nil) { self.token = token }

    func read() -> String? { lock.withLock { token } }
    func write(_ token: String) { lock.withLock { self.token = token } }
    func delete() { lock.withLock { token = nil } }
}

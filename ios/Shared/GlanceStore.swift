import Foundation

/// Journée partagée avec les widgets (spec 036, FR-3610) : un fichier du conteneur commun, sur l'appareil seulement.
struct GlanceStore: Sendable {
    static let group = "group.app.shreddish"

    /// `nil` : conteneur absent (build sans signature) ; les widgets restent vides, l'app n'en dépend pas.
    let file: URL?

    init(folder: URL? = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: Self.group)) {
        file = folder?.appending(path: "day.json")
    }

    func read() -> WatchDay? {
        guard let file, let data = try? Data(contentsOf: file) else { return nil }
        return try? JSONDecoder().decode(WatchDay.self, from: data)
    }

    /// Vrai si le contenu a changé : seul cas où les widgets sont à rafraîchir (FR-3607).
    @discardableResult
    func write(_ day: WatchDay) -> Bool {
        guard let file, !day.hasSameContent(as: read()), let data = try? JSONEncoder().encode(day) else { return false }
        do {
            // Lisible téléphone verrouillé (écran verrouillé), après le premier déverrouillage.
            try data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            return true
        } catch {
            return false
        }
    }

    @discardableResult
    func clear() -> Bool {
        guard let file, FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) else { return false }
        return (try? FileManager.default.removeItem(at: file)) != nil
    }
}

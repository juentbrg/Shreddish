import Foundation
import StoreKit

/// Page « Rédiger un avis » de l'App Store (Profil → Noter Shreddish, FR-1719). Numéro de l'app lu dans la preuve de
/// téléchargement signée par Apple, en production seulement : rien avant la sortie, en TestFlight ni pendant la revue d'Apple,
/// où la fiche n'existe pas encore.
enum StoreReview {
    static func page() async -> URL? {
        #if DEBUG
        // Build de dev : jamais de demande de connexion à l'App Store ; ligne affichée pour les tests seulement.
        return ProcessInfo.processInfo.arguments.contains("-uitest-noter") ? page(appID: 1, environment: .production) : nil
        #else
        guard case let .verified(app)? = try? await AppTransaction.shared else { return nil }
        return page(appID: app.appID, environment: app.environment)
        #endif
    }

    static func page(appID: UInt64?, environment: AppStore.Environment) -> URL? {
        guard environment == .production, let appID, appID > 0 else { return nil }
        return URL(string: "https://apps.apple.com/app/id\(appID)?action=write-review")
    }
}

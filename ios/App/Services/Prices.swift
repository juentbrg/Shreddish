import Foundation
import Observation
import ShreddishCore
import SwiftData

/// Niveau de prix de l'appareil (spec 024) : région, devise, facteur recalé sur les tickets de caisse.
/// Lu par `Format.cost` et `Format.money` ; observable, les vues se mettent à jour après un ticket.
@MainActor
@Observable
final class Prices {
    static let shared = Prices()
    /// Tickets antérieurs ignorés après « Réinitialiser » (UserDefaults).
    static let calibrationStartKey = "priceCalibrationStart"

    private(set) var level = PriceLevel.calibrated(region: Prices.deviceRegion, receipts: [])

    static var deviceRegion: PriceRegion { PriceRegion.of(Locale.autoupdatingCurrent.region?.identifier) }

    private var calibrationStart: Date? {
        UserDefaults.standard.object(forKey: Self.calibrationStartKey) as? Date
    }

    /// Tickets pris en compte : saisis après la dernière réinitialisation.
    func samples(in context: ModelContext) -> [ReceiptSample] {
        let start = calibrationStart ?? .distantPast
        let recent = Set(((try? context.fetch(FetchDescriptor<ShoppingReceipt>())) ?? [])
            .filter { $0.recordedAt >= start }.map(\.planID))
        return ReceiptSample.all(in: context).filter { recent.contains($0.planID) }
    }

    func refresh(in context: ModelContext) {
        level = PriceLevel.calibrated(region: Self.deviceRegion, receipts: samples(in: context))
    }

    /// Niveau sans le ticket du planning comparé (sinon l'estimation se calerait sur lui).
    func level(excluding planID: UUID, in context: ModelContext) -> PriceLevel {
        PriceLevel.calibrated(region: Self.deviceRegion, receipts: samples(in: context), excluding: planID)
    }

    /// Bornes du budget hebdo dans la devise locale (20 à 300 € en France).
    var budgetRange: ClosedRange<Double> {
        level.localBudget(Preferences.weeklyBudgetRange.lowerBound)...level.localBudget(Preferences.weeklyBudgetRange.upperBound)
    }

    /// Raccourcis de budget dans la devise locale.
    var budgetPresets: [Double] { [40.0, 50, 60, 80, 100].map(level.localBudget) }

    /// Préférences neuves : budget par défaut converti (56 € en France, 75 CHF en Suisse).
    func newPreferences() -> Preferences {
        let preferences = Preferences()
        preferences.weeklyBudget = level.localBudget(preferences.weeklyBudget)
        return preferences
    }

    /// Repart des prix moyens de la région.
    func resetCalibration(at date: Date, in context: ModelContext) {
        UserDefaults.standard.set(date, forKey: Self.calibrationStartKey)
        refresh(in: context)
    }
}

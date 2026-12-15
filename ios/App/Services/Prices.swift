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

    private(set) var level = PriceLevel.calibrated(region: Prices.deviceRegion, habits: .stored(), receipts: [])

    static var deviceRegion: PriceRegion { PriceRegion.of(Locale.autoupdatingCurrent.region?.identifier) }

    private var calibrationStart: Date? {
        UserDefaults.standard.object(forKey: Self.calibrationStartKey) as? Date
    }

    /// Tickets pris en compte : saisis après la dernière réinitialisation.
    func samples(in context: ModelContext) -> [ReceiptSample] {
        ReceiptSample.all(in: context, since: calibrationStart ?? .distantPast)
    }

    func refresh(in context: ModelContext) {
        level = PriceLevel.calibrated(region: Self.deviceRegion, habits: .stored(), receipts: samples(in: context))
        UserDefaults.standard.set(level.factor, forKey: PriceLevel.factorKey)
    }

    /// Niveau sans le ticket du planning comparé (sinon l'estimation se calerait sur lui).
    func level(excluding planID: UUID, in context: ModelContext) -> PriceLevel {
        PriceLevel.calibrated(region: Self.deviceRegion, habits: .stored(), receipts: samples(in: context), excluding: planID)
    }

    /// Bornes du budget hebdo dans la devise locale (50 à 300 € par portion en France, FR-2409) ; le réglage, saisi par
    /// portion depuis le 2026-12-15, les prend pour une portion.
    func budgetRange(portions: Double) -> ClosedRange<Double> { level.budgetRange(portions: portions) }

    /// Raccourcis de budget dans la devise locale (une portion pour le réglage, 2026-12-15).
    func budgetPresets(portions: Double) -> [Double] { level.budgetPresets(portions: portions) }

    /// Préférences neuves : budget par défaut converti (60 € en France, 80 CHF en Suisse).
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

import Foundation

/// Région de prix (spec 024) : coûts stockés en « euros France » (table Open Prices), convertis à l'affichage
/// dans la devise de l'utilisateur. Budget et montant payé en caisse restent dans sa devise, tels que saisis.
public struct PriceRegion: Sendable, Equatable {
    public let code: String
    /// Code ISO 4217.
    public let currency: String
    /// Euros France → devise locale, avant calibration.
    public let baseFactor: Double
    /// Région gérée (prix France transposables) ; ailleurs : prix France en euros, marqués « estimation France ».
    public let isSupported: Bool

    /// Niveaux de prix alimentation et boissons non alcoolisées, Eurostat `prc_ppp_ind` (A0101, UE27 = 100),
    /// 2024 : FR 110,1, BE 105,3, LU 124,8, CH 158,5. Taux moyen 2024 (`ert_bil_eur_a`) : 1 € = 0,9526 CHF.
    /// Facteur = indice du pays ÷ indice France (× taux pour le franc suisse).
    public static let france = PriceRegion(code: "FR", currency: "EUR", baseFactor: 1, isSupported: true)
    static let supported: [String: PriceRegion] = [
        "FR": france,
        "MC": PriceRegion(code: "MC", currency: "EUR", baseFactor: 1, isSupported: true),
        "BE": PriceRegion(code: "BE", currency: "EUR", baseFactor: 0.96, isSupported: true),
        "LU": PriceRegion(code: "LU", currency: "EUR", baseFactor: 1.13, isSupported: true),
        "CH": PriceRegion(code: "CH", currency: "CHF", baseFactor: 1.37, isSupported: true),
    ]

    /// Région de l'appareil ; pays non géré : prix France en euros.
    public static func of(_ regionCode: String?) -> PriceRegion {
        guard let code = regionCode?.uppercased() else { return france }
        return supported[code] ?? PriceRegion(code: code, currency: "EUR", baseFactor: 1, isSupported: false)
    }
}

/// Ticket réel d'un planning : montant payé (devise locale) face au ticket estimé (euros France).
public struct ReceiptSample: Sendable, Equatable {
    public let planID: UUID
    public let paid: Double
    public let estimatedFrance: Double

    public init(planID: UUID, paid: Double, estimatedFrance: Double) {
        self.planID = planID
        self.paid = paid
        self.estimatedFrance = estimatedFrance
    }
}

/// Habitudes d'achat (spec 024, FR-2407) : type de magasin et gamme, facteur sur les prix du catalogue. Mesuré
/// sur Open Prices le 2026-11-30 : à produit identique, hyper ≈ supermarché, proximité +8 % (Franprix, Monoprix,
/// Carrefour City) ; panier type au 1er quartile des relevés −9 % du catalogue, à la médiane +28 %.
/// Réglage de l'appareil (UserDefaults), sans champ de schéma.
public struct ShoppingHabits: Codable, Sendable, Equatable {
    public enum Store: String, Codable, Sendable, CaseIterable {
        case supermarket, convenience
    }

    public enum Range: String, Codable, Sendable, CaseIterable {
        case budget, mixed, brands
    }

    public var store: Store
    public var range: Range

    public init(store: Store = .supermarket, range: Range = .mixed) {
        self.store = store
        self.range = range
    }

    public static let standard = ShoppingHabits()
    public static let storeKey = "shoppingStore"
    public static let rangeKey = "shoppingRange"

    public var factor: Double {
        let store = self.store == .convenience ? 1.08 : 1
        let range: Double = switch self.range {
        case .budget: 0.91
        case .mixed: 1
        case .brands: 1.28
        }
        return store * range
    }

    public static func stored(in defaults: UserDefaults = .standard) -> ShoppingHabits {
        ShoppingHabits(
            store: defaults.string(forKey: storeKey).flatMap(Store.init(rawValue:)) ?? .supermarket,
            range: defaults.string(forKey: rangeKey).flatMap(Range.init(rawValue:)) ?? .mixed
        )
    }
}

/// Facteur appliqué aux prix : base de la région et des habitudes d'achat, recalé sur les tickets de caisse de l'utilisateur
/// (magasin, région, habitudes). Calculé à chaque fois, jamais stocké : pas de dérive d'un ajustement à l'autre.
public struct PriceLevel: Sendable, Equatable {
    public static let minReceipts = 2
    /// Ticket estimé trop petit pour comparer (courses déjà faites, planning d'un jour).
    public static let minEstimate = 10.0
    /// Écart admis autour de la base de la région.
    public static let clamp = 0.6...1.6

    public let region: PriceRegion
    public let factor: Double
    /// Tickets pris en compte ; 0 : base de la région.
    public let receiptCount: Int
    /// Facteur des habitudes d'achat compris dans la base.
    public let habitsFactor: Double

    public init(region: PriceRegion, factor: Double, receiptCount: Int, habitsFactor: Double = 1) {
        self.region = region
        self.factor = factor
        self.receiptCount = receiptCount
        self.habitsFactor = habitsFactor
    }

    /// Base sans tickets : région × habitudes d'achat.
    public var base: Double { region.baseFactor * habitsFactor }

    public static let france = PriceLevel(region: .france, factor: 1, receiptCount: 0)
    /// Facteur courant de l'appareil (UserDefaults), lu par les cibles adaptées au budget (spec 027, FR-2717).
    public static let factorKey = "priceFactor"

    /// Médiane des rapports payé ÷ estimé, bornée autour de la base ; au moins `minReceipts` tickets.
    /// `excluding` : planning dont on compare le ticket (sans lui-même dans le calcul).
    public static func calibrated(
        region: PriceRegion, habits: ShoppingHabits = .standard, receipts: [ReceiptSample], excluding planID: UUID? = nil
    ) -> PriceLevel {
        let base = region.baseFactor * habits.factor
        let ratios = receipts
            .filter { $0.planID != planID && $0.estimatedFrance >= minEstimate && $0.paid > 0 }
            .map { $0.paid / $0.estimatedFrance }
            .sorted()
        guard ratios.count >= minReceipts else {
            return PriceLevel(region: region, factor: base, receiptCount: 0, habitsFactor: habits.factor)
        }
        let middle = ratios.count / 2
        let median = ratios.count.isMultiple(of: 2) ? (ratios[middle - 1] + ratios[middle]) / 2 : ratios[middle]
        let bounds = (base * clamp.lowerBound)...(base * clamp.upperBound)
        return PriceLevel(
            region: region, factor: min(max(median, bounds.lowerBound), bounds.upperBound), receiptCount: ratios.count,
            habitsFactor: habits.factor
        )
    }

    public var isCalibrated: Bool { receiptCount > 0 }

    /// Coût du catalogue (euros France) dans la devise locale.
    public func local(_ franceAmount: Double) -> Double { franceAmount * factor }

    /// Montant local (budget) en euros France, pour la génération et les contrôles.
    public func france(_ localAmount: Double) -> Double { factor > 0 ? localAmount / factor : localAmount }

    /// Écart avec les prix moyens de la région, en pourcentage entier signé (−8 : 8 % moins cher).
    public var adjustmentPercent: Int { Int(((factor / base - 1) * 100).rounded()) }

    /// Budget hebdo par défaut et bornes du réglage, dans la devise locale (arrondis à 5).
    public func localBudget(_ franceAmount: Double) -> Double {
        (franceAmount * region.baseFactor / 5).rounded() * 5
    }

    /// Budget hebdo le plus bas réellement tenable pour un sportif, par portion, en euros France (spec 024, FR-2409) :
    /// en dessous, les cibles de protéines ne tiennent plus avec les prix relevés (évaluations à 55 €). Converti par
    /// pays avec son niveau de prix (`PriceRegion.baseFactor`).
    public static let minimumWeeklyBudgetFrance = 50.0
    public static let maximumWeeklyBudgetFrance = 300.0

    /// Bornes du budget hebdo du foyer dans la devise locale : 50 à 300 € par portion en France, 70 à 410 CHF en Suisse.
    public func budgetRange(portions: Double = 1) -> ClosedRange<Double> {
        let share = max(portions, 1)
        return localBudget(Self.minimumWeeklyBudgetFrance * share)...localBudget(Self.maximumWeeklyBudgetFrance * share)
    }

    /// Raccourcis de budget du foyer dans la devise locale, tous au-dessus du minimum.
    public func budgetPresets(portions: Double = 1) -> [Double] {
        let share = max(portions, 1)
        return Array(Set([50.0, 60, 70, 80, 100].map { localBudget($0 * share) })).sorted()
    }
}

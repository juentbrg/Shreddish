import Foundation

/// Mode des rappels pour boire (spec 034, FR-3405, FR-3406).
public enum HydrationReminderMode: String, Codable, Sendable, CaseIterable {
    /// Seulement en retard d'au moins un verre sur le plan du jour.
    case smart
    /// Toutes les X heures dans la plage éveillée.
    case interval
}

/// Réglages de l'hydratation (spec 034, FR-3401), propres à l'appareil. Désactivée par défaut.
public struct HydrationSettings: Codable, Equatable, Sendable {
    public static let glassOptions = [150, 200, 250, 330, 500, 750]
    public static let intervalOptions = [60, 90, 120, 180, 240]
    public static let manualRange = HydrationGoal.manualRange

    public var enabled = false
    public var mode = HydrationReminderMode.smart
    /// Plage éveillée, en minutes depuis minuit.
    public var wakeStartMinutes = 8 * 60
    public var wakeEndMinutes = 22 * 60
    /// Verre ou gourde, en ml.
    public var glassMl = 250
    public var intervalMinutes = 120
    /// Objectif posé à la main ; `nil` : calcul automatique.
    public var manualGoalMl: Int?

    public init() {}

    /// Plage utilisable : fin au moins 2 h après le début (une heure de plan, une heure sans rappel).
    public var window: HydrationWindow {
        let start = min(max(wakeStartMinutes, 0), 1439 - 120)
        return HydrationWindow(startMinutes: start, endMinutes: min(max(wakeEndMinutes, start + 120), 1439))
    }

    // Champs ajoutés plus tard : défaut si absents.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = HydrationSettings()
        func value<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            (try? container.decodeIfPresent(T.self, forKey: key)) ?? fallback
        }
        enabled = value(.enabled, defaults.enabled)
        mode = value(.mode, defaults.mode)
        wakeStartMinutes = value(.wakeStartMinutes, defaults.wakeStartMinutes)
        wakeEndMinutes = value(.wakeEndMinutes, defaults.wakeEndMinutes)
        glassMl = value(.glassMl, defaults.glassMl)
        intervalMinutes = value(.intervalMinutes, defaults.intervalMinutes)
        manualGoalMl = try? container.decodeIfPresent(Int.self, forKey: .manualGoalMl)
    }
}

/// Plage éveillée d'un jour, minutes depuis minuit.
public struct HydrationWindow: Equatable, Sendable {
    public var startMinutes: Int
    public var endMinutes: Int

    public init(startMinutes: Int, endMinutes: Int) {
        self.startMinutes = startMinutes
        self.endMinutes = endMinutes
    }

    /// Fin du plan : rien dans la dernière heure avant la fin de plage (FR-3404).
    public var planEndMinutes: Int { endMinutes - HydrationPlan.quietLastMinutes }
    var span: Int { max(planEndMinutes - startMinutes, 1) }
}

/// Objectif d'eau bue du jour (spec 034, FR-3402) : boissons seulement, hors eau des aliments, en ml.
///
/// Source : EFSA Panel on Dietetic Products, Nutrition and Allergies (NDA), Scientific Opinion on Dietary Reference
/// Values for water, EFSA Journal 2010;8(3):1459, https://doi.org/10.2903/j.efsa.2010.1459 (DOI vérifié le 2026-12-21).
/// - 30 ml/kg/j d'eau totale chez l'adulte : recommandation nordique (NNR 2004) rapportée par l'EFSA (§ 4, p. 26 ;
///   la France, AFSSA 2001, donne 25 à 35 ml/kg/j au même endroit).
/// - Boissons : jusqu'à 80 % de l'eau totale (§ 6.6 ; 70 à 80 % au § 6.1) → 30 × 0,8 = 24 ml/kg/j bus.
/// - Plancher 1,6 L : boissons nécessaires aux femmes pour une urine à 500 mosm/L (§ 6.6 ; 2,0 L chez l'homme).
/// - Plafond 3,2 L : boissons des gros buveurs masculins (§ 6.6). L'EFSA ne pose aucune limite haute (§ 6.10) :
///   plafond choisi par l'app sur cette valeur.
/// - Bonus d'activité, choix de l'app : sueur de 1 à 2 L/h pendant l'effort (§ 5.1.2.2), borne basse 1 L/h ;
///   dépense active au-dessus de la moyenne, 1 ml/kcal (D-A-CH 2008 rapporté par l'EFSA, p. 27). Le plus grand
///   des deux, sans s'additionner.
public enum HydrationGoal {
    public static let totalWaterMlPerKg = 30
    public static let beveragePercent = 80
    public static let floorMl = 1600
    public static let ceilingMl = 3200
    public static let sweatMlPerHour = 1000
    public static let mlPerActiveKcal = 1
    public static let manualRange = 500...5000
    public static let step = 50

    /// Objectif du jour. `trainingMinutes` : sport prévu aujourd'hui ; `extraActiveKcal` : dépense active du jour
    /// au-dessus de la moyenne (Santé). `manualMl` posé : il remplace le calcul (arrondi, borné à `manualRange`).
    public static func dailyMl(weightKg: Double?, trainingMinutes: Int = 0, extraActiveKcal: Int = 0, manualMl: Int? = nil) -> Int {
        if let manualMl {
            return min(max(roundToStep(manualMl), manualRange.lowerBound), manualRange.upperBound)
        }
        // Calcul entier (dixièmes de kg) : même résultat au millilitre près sur iOS et Android.
        let base = weightKg.map { kg in
            let tenths = Int((kg * 10).rounded())
            return tenths * totalWaterMlPerKg * beveragePercent / 1000
        } ?? floorMl
        let bonus = max(max(trainingMinutes, 0) * sweatMlPerHour / 60, max(extraActiveKcal, 0) * mlPerActiveKcal)
        return min(max(roundToStep(base + bonus), floorMl), ceilingMl)
    }

    /// Arrondi aux 50 ml, demi-pas vers le haut.
    public static func roundToStep(_ ml: Int) -> Int { (ml + step / 2) / step * step }
}

/// Plan du jour et rappels pour boire (spec 034, FR-3404 à FR-3406), en minutes depuis minuit.
public enum HydrationPlan {
    /// Aucune quantité prévue ni rappel dans la dernière heure de la plage éveillée.
    public static let quietLastMinutes = 60
    /// Écart minimal avec un rappel de repas.
    public static let mealGapMinutes = 20
    /// Rappels intelligents : pas avant ce délai après l'instant présent (saisie, ouverture de l'app).
    public static let smartGraceMinutes = 15
    /// Écart minimal entre deux rappels pour boire, après décalage autour des repas.
    public static let minGapMinutes = 15
    public static let snoozeMinutes = 30

    /// Quantité attendue à `minutes` : répartie régulièrement du début de plage à une heure avant la fin.
    public static func expectedMl(at minutes: Int, goalMl: Int, window: HydrationWindow) -> Int {
        let elapsed = min(max(minutes - window.startMinutes, 0), window.span)
        return (goalMl * elapsed + window.span / 2) / window.span
    }

    /// Points du plan : chaque heure pleine depuis le début de plage, puis la fin du plan (objectif atteint).
    public static func checkpoints(goalMl: Int, window: HydrationWindow) -> [(minutes: Int, ml: Int)] {
        var points: [(minutes: Int, ml: Int)] = []
        var minutes = window.startMinutes + 60
        while minutes < window.planEndMinutes {
            points.append((minutes, expectedMl(at: minutes, goalMl: goalMl, window: window)))
            minutes += 60
        }
        points.append((window.planEndMinutes, goalMl))
        return points
    }

    /// Heures des rappels d'un jour. `nowMinutes` : nil pour un jour à venir (rien de bu, plage entière).
    /// `mealMinutes` : heures des rappels de repas du jour. `snoozedUntil` : « Plus tard » touché (aujourd'hui).
    public static func reminderMinutes(
        settings: HydrationSettings, goalMl: Int, drunkMl: Int, nowMinutes: Int?, mealMinutes: [Int] = [],
        snoozedUntil: Int? = nil
    ) -> [Int] {
        let window = settings.window
        let glass = max(settings.glassMl, 1)
        // Objectif atteint : plus aucun rappel ce jour-là (deux modes).
        guard drunkMl < goalMl else { return [] }
        // « Plus tard » encore à venir ; un report passé est ignoré.
        let snooze = snoozedUntil.flatMap { until in (nowMinutes.map { until > $0 } ?? false) ? until : nil }
        var times: [Int]
        switch settings.mode {
        case .smart:
            // Rappel k : le plan dépasse le bu d'au moins k verres, en supposant que rien n'est bu d'ici là.
            let notBefore = max(nowMinutes.map { $0 + smartGraceMinutes } ?? window.startMinutes, snooze ?? 0)
            let count = (goalMl - drunkMl) / glass
            times = (0..<max(count, 0)).map { k in
                let need = drunkMl + (k + 1) * glass
                return max(window.startMinutes + (need * window.span + goalMl - 1) / goalMl, notBefore)
            }
        case .interval:
            let step = max(settings.intervalMinutes, 15)
            let notBefore = max((nowMinutes ?? (window.startMinutes - 1)) + 1, snooze ?? 0)
            times = stride(from: window.startMinutes + step, through: window.planEndMinutes, by: step).filter { $0 >= notBefore }
            if let snooze { times.insert(snooze, at: 0) }
        }
        return spaced(times, meals: mealMinutes, window: window)
    }

    /// Rappels hors des 20 min autour d'un repas (décalés après lui), avant la dernière heure, espacés de 15 min.
    static func spaced(_ times: [Int], meals: [Int], window: HydrationWindow) -> [Int] {
        var kept: [Int] = []
        for time in times.sorted() {
            var shifted = time
            var moved = true
            while moved {
                moved = false
                for meal in meals.sorted() where abs(shifted - meal) < mealGapMinutes {
                    shifted = meal + mealGapMinutes
                    moved = true
                }
            }
            guard shifted <= window.planEndMinutes else { continue }
            if let last = kept.last, shifted - last < minGapMinutes { continue }
            kept.append(shifted)
        }
        return kept
    }
}

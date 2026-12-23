import Foundation
import SwiftData

/// Export RGPD (spec 017, FR-1714) : toutes les données de l'utilisateur dans un fichier JSON lisible.
/// Photos de progrès : date et pose seulement, les images restent sur l'iPhone.
public enum DataExport {
    @MainActor
    /// `prices` : devise et facteur de l'appareil (spec 024) ; coûts des plannings en euros France.
    public static func payload(in context: ModelContext, prices: PriceLevel = .france, now: Date = .now) -> [String: Any] {
        func fetch<T: PersistentModel>(_ type: T.Type) -> [T] { (try? context.fetch(FetchDescriptor<T>())) ?? [] }
        let plans = fetch(WeeklyPlan.self).sorted { $0.startDayKey < $1.startDayKey }
        let memberWeights = fetch(MemberWeight.self).sorted { $0.dayKey < $1.dayKey }
        let memberIntakes = fetch(MemberIntake.self).sorted { $0.loggedAt < $1.loggedAt }
        return [
            "exportedAt": date(now),
            "prices": [
                "region": prices.region.code, "currency": prices.region.currency, "factor": prices.factor,
                "calibratedOnReceipts": prices.receiptCount,
                // Budget saisi par portion (2026-12-15) : total du foyer = weeklyBudget × (1 + somme des portions des membres).
                "note": "Plan costs: euros at French prices; multiply by factor for local currency. Budget and receipts: local currency. "
                    + "preferences.weeklyBudget is per serving (one adult) per week; household budget = weeklyBudget × (1 + sum of household[].portion).",
            ] as [String: Any],
            "profile": fetch(Profile.self).map(profile),
            "preferences": fetch(Preferences.self).map(preferences),
            "plans": plans.map(plan),
            // Écarts notés un jour sans planning (FR-018e).
            "daysWithoutPlan": PlanStore.freeDays(in: context).filter { !$0.extras.isEmpty }.sorted { $0.dayKey < $1.dayKey }
                .map { ["day": day($0.dayKey), "extras": $0.sortedExtras.map(extra)] as [String: Any] },
            "weights": fetch(WeightEntry.self).sorted { $0.dayKey < $1.dayKey }
                .map { ["day": day($0.dayKey), "kg": $0.weightKg] },
            "measurements": fetch(BodyMeasurement.self).sorted { $0.dayKey < $1.dayKey }.map(measurement),
            "progressPhotos": fetch(ProgressPhoto.self).sorted { $0.dayKey < $1.dayKey }
                .map { ["day": day($0.dayKey), "pose": $0.poseRaw] },
            "recipes": fetch(SavedRecipe.self).sorted { $0.savedAt < $1.savedAt }.map(recipe),
            "household": fetch(HouseholdMember.self).sorted { $0.createdAt < $1.createdAt }.map { member in
                [
                    "name": member.name, "portion": member.portion, "sex": opt(member.sexRaw),
                    "birthDate": opt(member.birthDate.map(date)), "heightCm": opt(member.heightCm),
                    "weightKg": opt(member.weightKg), "activity": opt(member.activityRaw), "goal": opt(member.goalRaw),
                    "weights": memberWeights.filter { $0.memberID == member.id }
                        .map { ["day": day($0.dayKey), "kg": $0.weightKg] },
                    "allergies": member.allergyList,
                    "journal": memberIntakes.filter { $0.memberID == member.id }.map { entry in
                        ["day": day(entry.dayKey), "name": entry.name, "macros": macros(entry.macros)] as [String: Any]
                    },
                ] as [String: Any]
            },
            "receipts": fetch(ShoppingReceipt.self).sorted { $0.recordedAt < $1.recordedAt }.map { receipt in
                [
                    "weekStart": opt(plans.first { $0.id == receipt.planID }.map { day($0.startDayKey) }),
                    "paid": receipt.amountEUR, "recordedAt": date(receipt.recordedAt),
                ] as [String: Any]
            },
            "water": fetch(WaterEntry.self).sorted { $0.drankAt < $1.drankAt }
                .map { ["day": day($0.dayKey), "ml": $0.ml, "at": date($0.drankAt)] as [String: Any] },
            "quickFoods": fetch(QuickFood.self).sorted { $0.name < $1.name }.map { food in
                [
                    "name": food.name, "per100g": macros(food.per100g), "lastGrams": food.lastGrams,
                    "barcode": opt(food.barcode), "favorite": food.isFavorite,
                    "allergens": food.allergens.map(\.rawValue).sorted(), "traces": food.traces.map(\.rawValue).sorted(),
                ] as [String: Any]
            },
        ]
    }

    @MainActor
    public static func data(in context: ModelContext, prices: PriceLevel = .france, now: Date = .now) throws -> Data {
        try JSONSerialization.data(
            withJSONObject: payload(in: context, prices: prices, now: now), options: [.prettyPrinted, .sortedKeys]
        )
    }

    // MARK: - Entités

    private static func profile(_ profile: Profile) -> [String: Any] {
        [
            "sex": profile.sexRaw, "birthDate": date(profile.birthDate), "heightCm": profile.heightCm,
            "weightKg": profile.weightKg, "activity": profile.activityRaw, "goal": profile.goalRaw,
            "proteinPerKg": opt(profile.proteinPerKg), "fatPerKg": opt(profile.fatPerKg),
            "calorieAdjustment": opt(profile.calorieAdjustment), "dailyActivity": opt(profile.dailyActivityRaw),
            "trainingSessionsPerWeek": opt(profile.trainingSessionsPerWeek),
            "trainingMinutes": opt(profile.trainingMinutes), "trainingIntensity": opt(profile.trainingIntensityRaw),
            "tdeeAdjustmentKcal": opt(profile.tdeeAdjustmentKcal),
            "disclaimerAcceptedAt": opt(profile.disclaimerAcceptedAt.map(date)),
        ]
    }

    private static func preferences(_ prefs: Preferences) -> [String: Any] {
        [
            "mealsPerDay": prefs.mealsPerDay, "maxPrepMinutes": prefs.maxPrepMinutes,
            "weeklyBudget": prefs.weeklyBudget, "budgetTolerance": prefs.tolerance,
            "allergies": prefs.allergyList, "dislikedFoods": prefs.excludedFoods, "likedFoods": prefs.likedFoods,
            "diets": prefs.diets.map(\.rawValue), "equipment": prefs.equipment, "batchCooking": prefs.batchCooking,
            "supplements": prefs.supplementList, "trainingTime": opt(prefs.trainingTimeLabel),
            "eatingWindow": opt(prefs.eatingWindow?.label), "store": opt(prefs.customStoreName ?? prefs.storeRaw),
            "city": opt(prefs.city), "ingredientAvailability": prefs.availability.rawValue,
            "dayStructure": opt(prefs.dayStructure?.map { ["type": $0.type.rawValue, "time": $0.time] }),
            "variety": prefs.varietyChoice?.rawValue ?? Variety.autoRawValue,
            "smartBuyChoices": SmartBuyChoices.all(),
            "manualStock": ManualStock.items().map {
                [
                    "product": $0.productId, "quantity": $0.quantity, "addedDay": $0.addedDay, "estimated": $0.estimated,
                    "frozen": $0.frozen,
                ] as [String: Any]
            },
            "stockRemovals": ManualStock.removals(),
        ]
    }

    private static func plan(_ plan: WeeklyPlan) -> [String: Any] {
        [
            "startDay": day(plan.startDayKey), "createdAt": date(plan.createdAt),
            "targets": opt(plan.targets.map { targets in
                [
                    "kcal": targets.targetKcal, "proteinG": targets.proteinG, "carbsG": targets.carbsG,
                    "fatG": targets.fatG, "bmr": targets.bmr, "tdee": targets.tdee,
                ]
            }),
            "days": plan.sortedDays.map { dayPlan in
                [
                    "day": day(dayPlan.dayKey),
                    "meals": dayPlan.sortedMeals.map { meal in
                        [
                            "type": meal.typeRaw, "name": meal.name, "time": opt(meal.time),
                            "status": meal.statusRaw, "eatenFraction": opt(meal.eatenFraction),
                            "macros": macros(meal.macros), "costEUR": meal.costEUR, "prepMinutes": meal.prepMinutes,
                            "ingredients": meal.ingredients.map(ingredient), "steps": meal.steps,
                        ] as [String: Any]
                    },
                    "extras": dayPlan.sortedExtras.map(extra),
                ] as [String: Any]
            },
        ]
    }

    private static func extra(_ extra: ExtraEntry) -> [String: Any] {
        [
            "name": extra.name, "quantity": opt(extra.quantityLabel), "macros": macros(extra.macros),
            "loggedAt": date(extra.loggedAt),
        ]
    }

    private static func measurement(_ entry: BodyMeasurement) -> [String: Any] {
        [
            "day": day(entry.dayKey), "waistCm": opt(entry.waistCm), "hipsCm": opt(entry.hipsCm),
            "chestCm": opt(entry.chestCm), "armCm": opt(entry.armCm), "thighCm": opt(entry.thighCm),
        ]
    }

    private static func recipe(_ recipe: SavedRecipe) -> [String: Any] {
        [
            "type": recipe.typeRaw, "name": recipe.name, "macros": macros(recipe.macrosTotal),
            "costEUR": recipe.costEUR, "prepMinutes": recipe.prepMinutes,
            "ingredients": recipe.ingredients.map(ingredient), "steps": recipe.steps, "savedAt": date(recipe.savedAt),
        ]
    }

    // MARK: - Valeurs

    private static func ingredient(_ item: IngredientDTO) -> [String: Any] {
        ["name": item.name, "quantity": item.quantity, "unit": item.unit, "costEUR": item.costEur]
    }

    private static func macros(_ totals: MacroTotals) -> [String: Any] {
        ["kcal": totals.kcal, "proteinG": totals.proteinG, "carbsG": totals.carbsG, "fatG": totals.fatG]
    }

    private static func day(_ key: Int) -> String {
        let day = LocalDay(key: key)
        return String(format: "%04d-%02d-%02d", day.year, day.month, day.day)
    }
    private static func date(_ value: Date) -> String { ISO8601DateFormatter().string(from: value) }
    private static func opt(_ value: Any?) -> Any { value ?? NSNull() }
}

private extension SavedRecipe {
    var macrosTotal: MacroTotals { MacroTotals(kcal: kcal, proteinG: proteinG, carbsG: carbsG, fatG: fatG) }
}

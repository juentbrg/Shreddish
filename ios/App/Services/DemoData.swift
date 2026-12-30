#if DEBUG
import ShreddishCore
import SwiftData
import SwiftUI
import UIKit

/// Semaine d'exemple, personne fictive (`-uitest -uitest-demo`) : captures d'écran et comparaison aux maquettes (spec 035).
@MainActor
enum DemoData {
    private struct Dish {
        let type: MealType
        let name: String
        let minutes: Int
        let macros: MacroTotals
        let foods: [IngredientDTO]
        let steps: [String]
    }

    private static func food(_ name: String, _ quantity: Double, _ aisle: Aisle, _ cost: Double, unit: String = "g", piece: Double? = nil) -> IngredientDTO {
        IngredientDTO(name: name, quantity: quantity, unit: unit, aisle: aisle, costEur: cost, pieceG: piece)
    }

    private static let breakfasts = [
        Dish(type: .breakfast, name: "Porridge au fromage blanc", minutes: 10, macros: .init(kcal: 567, proteinG: 38, carbsG: 74, fatG: 12), foods: [
            food("Fromage blanc 0 %", 200, .cremerie, 0.6), food("Flocons d'avoine", 70, .epicerie, 0.2),
            food("Banane", 1, .fruitsLegumes, 0.3, unit: "piece", piece: 120), food("Miel", 10, .epicerie, 0.1),
        ], steps: ["Fais chauffer les flocons d'avoine 5 min avec 15 cl d'eau.", "Coupe la banane en rondelles.", "Mélange avec le fromage blanc, ajoute le miel."]),
        Dish(type: .breakfast, name: "Tartines, œufs et pomme", minutes: 12, macros: .init(kcal: 498, proteinG: 26, carbsG: 58, fatG: 17), foods: [
            food("Pain complet", 90, .boulangerie, 0.4), food("Œufs", 2, .cremerie, 0.6, unit: "piece", piece: 55),
            food("Pomme", 1, .fruitsLegumes, 0.4, unit: "piece", piece: 150),
        ], steps: ["Fais griller le pain.", "Cuis les œufs 6 min.", "Coupe la pomme en quartiers."]),
    ]
    private static let lunches = [
        Dish(type: .lunch, name: "Poulet, riz et brocolis", minutes: 20, macros: .init(kcal: 425, proteinG: 43, carbsG: 48, fatG: 6), foods: [
            food("Filet de poulet", 150, .viandePoisson, 1.6), food("Riz basmati", 60, .epicerie, 0.2),
            food("Brocoli", 200, .surgeles, 0.5), food("Huile d'olive", 5, .epicerie, 0.1, unit: "ml"),
        ], steps: ["Fais cuire le riz 11 min.", "Cuis les brocolis 8 min à la vapeur.", "Saisis le poulet 6 min de chaque côté.", "Sers avec l'huile d'olive."]),
        Dish(type: .lunch, name: "Saumon, semoule et courgettes", minutes: 20, macros: .init(kcal: 512, proteinG: 36, carbsG: 50, fatG: 18), foods: [
            food("Pavé de saumon", 130, .viandePoisson, 2.8), food("Semoule de blé", 70, .epicerie, 0.2),
            food("Courgette", 200, .fruitsLegumes, 0.5),
        ], steps: ["Verse l'eau bouillante sur la semoule.", "Poêle les courgettes 8 min.", "Cuis le saumon 4 min de chaque côté."]),
        Dish(type: .lunch, name: "Lentilles, carottes et œufs", minutes: 25, macros: .init(kcal: 468, proteinG: 31, carbsG: 52, fatG: 14), foods: [
            food("Lentilles vertes", 80, .epicerie, 0.3), food("Carottes", 150, .fruitsLegumes, 0.3),
            food("Œufs", 2, .cremerie, 0.6, unit: "piece", piece: 55),
        ], steps: ["Cuis les lentilles 20 min avec les carottes.", "Cuis les œufs 6 min.", "Assaisonne et sers."]),
    ]
    private static let snacks = [
        Dish(type: .snack, name: "Skyr et amandes", minutes: 2, macros: .init(kcal: 427, proteinG: 32, carbsG: 35, fatG: 17), foods: [
            food("Skyr nature", 250, .cremerie, 1.1), food("Amandes", 25, .epicerie, 0.4),
            food("Pomme", 1, .fruitsLegumes, 0.4, unit: "piece", piece: 150),
        ], steps: ["Coupe la pomme.", "Mélange tout."]),
        Dish(type: .snack, name: "Fromage blanc et banane", minutes: 2, macros: .init(kcal: 318, proteinG: 22, carbsG: 41, fatG: 6), foods: [
            food("Fromage blanc 0 %", 200, .cremerie, 0.6), food("Banane", 1, .fruitsLegumes, 0.3, unit: "piece", piece: 120),
        ], steps: ["Coupe la banane, mélange."]),
    ]
    private static let dinners = [
        Dish(type: .dinner, name: "Omelette aux pommes de terre", minutes: 25, macros: .init(kcal: 422, proteinG: 26, carbsG: 38, fatG: 18), foods: [
            food("Œufs", 3, .cremerie, 0.9, unit: "piece", piece: 55), food("Pommes de terre", 250, .fruitsLegumes, 0.4),
            food("Oignon", 60, .fruitsLegumes, 0.1),
        ], steps: ["Coupe les pommes de terre en dés, fais-les dorer 15 min.", "Ajoute l'oignon émincé 5 min.", "Verse les œufs battus, cuis 5 min à feu doux."]),
        Dish(type: .dinner, name: "Pâtes à la bolognaise", minutes: 25, macros: .init(kcal: 491, proteinG: 38, carbsG: 58, fatG: 11), foods: [
            food("Pâtes complètes", 75, .epicerie, 0.2), food("Bœuf haché 5 %", 125, .viandePoisson, 1.8),
            food("Tomates", 200, .fruitsLegumes, 0.6),
        ], steps: ["Fais revenir le bœuf 5 min.", "Ajoute les tomates, laisse mijoter 15 min.", "Cuis les pâtes, mélange."]),
        Dish(type: .dinner, name: "Dinde, épinards et patate douce", minutes: 30, macros: .init(kcal: 452, proteinG: 41, carbsG: 47, fatG: 9), foods: [
            food("Escalope de dinde", 150, .viandePoisson, 1.7), food("Épinards", 200, .surgeles, 0.6),
            food("Pommes de terre", 200, .fruitsLegumes, 0.3),
        ], steps: ["Fais cuire les pommes de terre 20 min.", "Poêle la dinde 8 min.", "Réchauffe les épinards."]),
    ]
    private static let times: [MealType: String] = [.breakfast: "08:00", .lunch: "12:30", .snack: "17:00", .dinner: "20:00"]

    private static func week(batch: Bool) -> WeekPlanDTO {
        func meal(_ dishes: [Dish], _ offset: Int) -> MealDTO {
            let dish = dishes[offset % dishes.count]
            return MealDTO(
                type: dish.type, name: dish.name, ingredients: dish.foods, steps: dish.steps, prepMinutes: dish.minutes,
                costEur: dish.foods.reduce(0) { $0 + $1.costEur }, kcal: dish.macros.kcal, proteinG: dish.macros.proteinG,
                carbsG: dish.macros.carbsG, fatG: dish.macros.fatG,
                prepSessionRef: batch && dish.type == .lunch && (1...4).contains(offset) ? 0 : nil, time: times[dish.type]
            )
        }
        let session = PrepSessionDTO(
            index: 0, dayOffset: 0, title: "Poulet, riz et lentilles pour 4 jours", durationMinutes: 80,
            steps: ["Préchauffe le four à 200 °C.", "Cuis tout le riz en une fois, 11 min.", "Rôtis le poulet 35 min.",
                    "Cuis les lentilles 20 min.", "Laisse refroidir moins de 2 h, puis mets en boîtes au réfrigérateur."]
        )
        return WeekPlanDTO(prepSessions: batch ? [session] : [], days: (0..<7).map { offset in
            DayPlanDTO(dayOffset: offset, meals: [meal(breakfasts, offset), meal(lunches, offset), meal(snacks, offset), meal(dinners, offset)])
        })
    }

    /// `-uitest-cale` : portions de chaque jour ajustées à la cible, comme une vraie semaine (captures de la fiche App Store).
    private static func fitted(_ week: WeekPlanDTO, to targets: NutritionTargets) -> WeekPlanDTO {
        guard ProcessInfo.processInfo.arguments.contains("-uitest-cale") else { return week }
        var week = week
        for day in week.days.indices {
            let factor = Double(targets.targetKcal) / week.days[day].meals.reduce(0) { $0 + $1.kcal }
            for index in week.days[day].meals.indices {
                week.days[day].meals[index].kcal *= factor
                week.days[day].meals[index].proteinG *= factor
                week.days[day].meals[index].carbsG *= factor
                week.days[day].meals[index].fatG *= factor
                week.days[day].meals[index].costEur *= factor
                for food in week.days[day].meals[index].ingredients.indices where week.days[day].meals[index].ingredients[food].unit != "piece" {
                    let exact = week.days[day].meals[index].ingredients[food].quantity * factor
                    week.days[day].meals[index].ingredients[food].quantity = exact < 20 ? exact.rounded() : (exact / 10).rounded() * 10
                }
            }
        }
        return week
    }

    /// Une fois, base vide : profil, semaine passée suivie, semaine en cours, pesées, eau, écarts, recettes, foyer.
    /// `-uitest-foyer` : deux personnes, des compléments, des allergies ; planche des réglages remplis.
    private static func seedHousehold(in context: ModelContext) {
        guard ProcessInfo.processInfo.arguments.contains("-uitest-foyer") else { return }
        context.insert(HouseholdMember(name: "Lou", portion: 0.75))
        context.insert(HouseholdMember(name: "Nino", portion: 0.5, createdAt: .now.addingTimeInterval(1)))
        guard let preferences = try? context.fetch(FetchDescriptor<Preferences>()).first else { return }
        preferences.allergyList = ["Lait", "Kiwi"]
        preferences.supplementList = ["Whey", "Créatine"]
        preferences.likedFoods = ["Avocat", "Saumon", "Tomate"]
        preferences.eatingWindow = .default
    }

    static func seed(model: AppModel, in context: ModelContext) {
        guard ProcessInfo.processInfo.arguments.contains("-uitest-demo"),
              ((try? context.fetchCount(FetchDescriptor<Profile>())) ?? 0) == 0 else { return openRequestedTab(model) }
        let today = model.today, now = model.clock.now
        let profile = Profile(
            sex: .male, birthDate: LocalDay(year: 1994, month: 3, day: 12).startDate(calendar: .current), heightCm: 178, weightKg: 78.4,
            activity: .moderate, goal: .cut
        )
        profile.disclaimerAcceptedAt = now
        context.insert(profile)
        let preferences = Preferences()
        preferences.batchCooking = true
        preferences.excludedFoods = ["Champignons"]
        // `-uitest-budget 95` : semaine dans le budget, pour les captures du site.
        if let budget = argument("-uitest-budget").flatMap(Double.init) { preferences.weeklyBudgetEUR = budget }
        context.insert(preferences)
        seedHousehold(in: context)
        guard let targets = profile.targets(clock: model.clock) else { return }
        _ = try? PlanStore.saveWeek(
            fitted(week(batch: false), to: targets), startDay: today.adding(days: -7), targets: targets, createdAt: now.addingTimeInterval(-7 * 86_400),
            today: today.adding(days: -7), in: context
        )
        for day in (try? context.fetch(FetchDescriptor<DayPlan>())) ?? [] {
            for meal in day.sortedMeals { meal.setStatus(day.offset == 4 && meal.type == .snack ? .skipped : .eaten, at: now) }
        }
        _ = try? PlanStore.saveWeek(fitted(week(batch: true), to: targets), startDay: today, targets: targets, createdAt: now, today: today, in: context)
        for (offset, kg) in [(-42, 82.1), (-35, 81.6), (-28, 80.9), (-21, 80.2), (-14, 79.5), (-9, 79.1), (-5, 78.7), (-1, 78.4)] {
            context.insert(WeightEntry(day: today.adding(days: offset), weightKg: kg, recordedAt: now))
        }
        model.hydration.settings.enabled = true
        for offset in -6 ... -1 { context.insert(WaterEntry(day: today.adding(days: offset), ml: offset == -4 ? 2000 : 2750, at: now)) }
        for _ in 0..<2 { context.insert(WaterEntry(day: today, ml: 250, at: now)) }
        for (index, dish) in ([lunches[0], dinners[1], breakfasts[0], lunches[1], snacks[0], dinners[0]]).enumerated() {
            let recipe = SavedRecipe(meal: MealDTO(
                type: dish.type, name: dish.name, ingredients: dish.foods, steps: dish.steps, prepMinutes: dish.minutes,
                costEur: dish.foods.reduce(0) { $0 + $1.costEur }, kcal: dish.macros.kcal, proteinG: dish.macros.proteinG,
                carbsG: dish.macros.carbsG, fatG: dish.macros.fatG, prepSessionRef: nil
            ), savedAt: now.addingTimeInterval(Double(-index) * 3600))
            recipe.isQueued = index < 2
            context.insert(recipe)
        }
        for (name, label, kcal) in [("Chocolat noir 70 %", "20 g", 114.0), ("Pomme", "1 pièce", 92)] where argument("-uitest-show") == "sheet-ecarts" {
            let extra = ExtraEntry(name: name, quantityLabel: label, macros: .init(kcal: kcal, proteinG: 1, carbsG: 12, fatG: 6), loggedAt: now)
            ((try? context.fetch(FetchDescriptor<DayPlan>())) ?? []).first { $0.day == today }?.extras.append(extra)
        }
        for (name, kcal, protein, grams) in [("Chocolat noir 70 %", 572.0, 9.0, 20.0), ("Comté", 409, 27, 30), ("Banane", 91, 1, 120), ("Amandes grillées", 634, 21, 25)] {
            let food = QuickFood(name: name, per100g: .init(kcal: kcal, proteinG: protein, carbsG: 20, fatG: 30), grams: grams, usedAt: now)
            food.isFavorite = kcal > 400 && kcal < 600
            context.insert(food)
        }
        try? context.save()
        openRequestedTab(model)
    }

    /// `-uitest-tab courses` : onglet de départ ; `-uitest-scroll 800` : page défilée de 800 points.
    private static func openRequestedTab(_ model: AppModel) {
        switch argument("-uitest-tab") {
        case "courses": model.selectedTab = .shopping
        case "recettes": model.selectedTab = .recipes
        case "suivi": model.selectedTab = .tracking
        default: break
        }
        guard let offset = argument("-uitest-scroll").flatMap(Double.init) else { return }
        Task {
            try? await Task.sleep(for: .seconds(1.2))
            let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
            var tallest: UIScrollView?
            for window in windows { findTallest(in: window, best: &tallest) }
            guard let tallest else { return }
            let bottom = tallest.contentSize.height - tallest.bounds.height + tallest.adjustedContentInset.bottom
            tallest.setContentOffset(CGPoint(x: 0, y: min(offset, max(bottom, 0))), animated: false)
        }
    }

    private static func findTallest(in view: UIView, best: inout UIScrollView?) {
        if let scroll = view as? UIScrollView, scroll.bounds.width > 200,
           scroll.contentSize.height > (best?.contentSize.height ?? 0) { best = scroll }
        for child in view.subviews { findTallest(in: child, best: &best) }
    }

    static func argument(_ name: String) -> String? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: name), arguments.indices.contains(index + 1) else { return nil }
        return arguments[index + 1]
    }
}
#endif

import Foundation
import ShreddishCore
import SwiftData

/// Orchestration de la génération : prompt → appel → validation → retry → sauvegarde (research R5, R6).
/// Déclenché seulement par une action de l'utilisateur, jamais en tâche de fond (FR-020).
@MainActor
final class PlanGenerator {
    let client: OpenAIClient
    private let access: any AIAccessProvider
    private let clock: any AppClock
    /// Correspondances ingrédient → Ciqual (spec 010).
    let matchCache: any FoodMatchCache
    /// Euros France → devise locale (spec 024) : budget saisi en devise locale, divisé avant la génération
    /// (coûts, contrôles et IA en euros France).
    var priceFactor: () -> Double = { Prices.shared.level.factor }

    init(
        client: OpenAIClient, access: any AIAccessProvider, clock: any AppClock,
        matchCache: any FoodMatchCache = InMemoryFoodMatchCache()
    ) {
        self.client = client
        self.access = access
        self.clock = clock
        self.matchCache = matchCache
    }

    struct Context: Sendable {
        /// Clé du build ou ticket du serveur de l'action (spec 031).
        let access: AIAccess
        let targets: NutritionTargets
        let goal: Goal
        var preferences: PromptPreferences
        var constraints: GenerationConstraints
        let model: String
        let resolver: NutritionResolver
        /// Huile ajoutée si les lipides manquent ; `nil` si exclue (allergie ou aliment non aimé).
        let oil: IngredientDTO?
        /// Ingrédients à écouler (spec 013), rapprochés de Ciqual.
        var pantry: [IngredientDTO] = []
        /// Restes du planning précédent (FR-1706), déduits du coût comme dans l'onglet Courses (spec 027, FR-2714).
        var carried: [IngredientDTO] = []
        /// Ingrédients proposés à l'IA en priorité : déclarés puis stock (FR-2725) ; déduits des courses une seule fois
        /// (le stock d'un nom déclaré est déjà écarté).
        var promptPantry: [IngredientDTO] { pantry + carried }
        /// Recettes sauvegardées à replacer (spec 014).
        var recipes: [MealDTO] = []
        /// Achats malins appliqués d'office (spec 027, FR-2718) : recettes nommées et chiffrées comme le produit acheté.
        var hacks: Set<String> = []
        /// Achats malins du planning comptés dans le ticket (appliqués ou acceptés sur la carte des courses).
        var shoppingAccepted: Set<String> = []
        /// Texte de la semaine reçu en flux (spec 017, FR-1717).
        var onText: (@Sendable (String) -> Void)?
    }

    /// L'IA prévoit une portion (spec 017) avec le budget d'une portion : le budget saisi (2026-12-15), ramené en euros
    /// France par `priceFactor`. `kind` : type d'action côté serveur ; accès demandé en dernier (quota consommé
    /// seulement si l'action part).
    private func context(
        profile: Profile, preferences: Preferences, kind: AIActionKind
    ) async throws(AIError) -> Context {
        let factor = priceFactor()
        guard let targets = profile.targets(clock: clock) else { throw .unexpected("Profil invalide") }
        var promptPreferences = preferences.promptPreferences
        promptPreferences.trainingSessionsPerWeek = profile.training?.sessionsPerWeek
        // Arrondi au centime : 137 CHF ÷ 1,37 = 99,999… sinon (spec 024).
        promptPreferences.weeklyBudgetEur = BudgetMath.cents(promptPreferences.weeklyBudgetEur / factor)
        promptPreferences.language = Self.outputLanguage
        // Variété : réglage, sinon adaptée au budget (FR-2720).
        promptPreferences.variety = profile.variety(clock: clock)
        var constraints = preferences.constraints(targets: targets.macros)
        constraints.weeklyBudgetEur /= factor
        let access = try await access.access(for: kind)
        return Context(
            access: access, targets: targets, goal: profile.goal, preferences: promptPreferences,
            constraints: constraints,
            model: AIConfig.defaultModel,
            resolver: NutritionResolver(cache: matchCache, supplements: preferences.ownedSupplementDetails),
            oil: Self.allowedOil(preferences.constraints(targets: targets.macros))
        )
    }

    /// Astuces d'un planning dans le contexte : repères de l'IA, réécriture des recettes, ticket.
    private func applyHacks(_ uses: [String: PlanHacks.Use], to ctx: inout Context) {
        ctx.hacks = Set(uses.filter { $0.value == .applied }.keys)
        ctx.shoppingAccepted = Set(uses.filter { $0.value != .declined }.keys)
        ctx.preferences.acceptedSmartBuys = PlanHacks.guideAccepted(choices: SmartBuyChoices.all(), uses: uses).sorted()
    }

    /// Langue de l'appareil pour les plats et recettes ; nil en français (spec 017, FR-1712).
    static var outputLanguage: String? {
        let code = Locale.current.language.languageCode?.identifier ?? "fr"
        return code == "fr" ? nil : code
    }

    /// Diviseur d'un budget du foyer (`periodBudget`) : portions du foyer × facteur de prix (budget local du foyer →
    /// euros France d'une portion).
    private func budgetShare(in store: ModelContext) -> Double {
        Household.portions(in: store) * priceFactor()
    }

    /// Contraintes d'une portion en euros France : budget saisi (une portion) ÷ facteur de prix.
    func perPortion(_ constraints: GenerationConstraints) -> GenerationConstraints {
        var constraints = constraints
        constraints.weeklyBudgetEur /= priceFactor()
        return constraints
    }

    // MARK: Semaine

    /// Génère et enregistre `dayCount` jours (1 à 7) à partir de `startDay` (aujourd'hui par défaut, ou plus tard : spec 006).
    /// Budget hebdo ramené à la période. Renvoie les avertissements (jours hors cible, période au-dessus du budget).
    @discardableResult
    func generateWeek(
        profile: Profile, preferences: Preferences, startDay: LocalDay? = nil, dayCount: Int = 7, pantry: [IngredientDTO] = [],
        recipes: [MealDTO] = [], in store: ModelContext, onText: (@Sendable (String) -> Void)? = nil
    ) async throws(AIError) -> [ValidationIssue] {
        let startDay = max(startDay ?? clock.today, clock.today)
        if let kcal = profile.targets(clock: clock)?.targetKcal {
            Household.refreshPortions(in: store, mainKcal: kcal, clock: clock)
        }
        var ctx = try await context(profile: profile, preferences: preferences, kind: .week)
        let dayCount = min(max(dayCount, 1), 7)
        ctx.preferences.weeklyBudgetEur *= Double(dayCount) / 7
        ctx.constraints.weeklyBudgetEur *= Double(dayCount) / 7
        ctx.constraints.dayCount = dayCount
        ctx.pantry = Self.resolvedPantry(pantry, resolver: ctx.resolver)
        ctx.carried = PlanStore.carriedStock(
            before: startDay, through: startDay.adding(days: dayCount - 1), declared: ctx.pantry, in: store
        )
        // Astuces (FR-2718) : achats malins déjà acceptés appliqués d'office seulement en budget serré sans eux.
        let hackUses = PlanHacks.atGeneration(
            choices: SmartBuyChoices.all(),
            tight: BudgetFloor.tight(
                days: dayCount, profile: profile, preferences: preferences, clock: clock, in: store, withCuts: false
            ) != nil
        )
        applyHacks(hackUses, to: &ctx)
        // Recette sauvegardée qui touche une allergie du foyer (ajoutée depuis) : jamais replacée.
        ctx.recipes = recipes.filter { AllergyGuard.conflict(in: $0, allergies: ctx.constraints.allergies) == nil }
        ctx.onText = onText
        let week: ValidationResult<WeekPlanDTO>
        do {
            week = try await requestWeek(ctx)
        } catch where error.isRetryable || error.isInfeasible {
            // Repli : une requête par jour en parallèle (research R5). Aussi quand l'IA refuse la semaine
            // entière (réponse jugée trop longue, spec 008) : un jour à la fois, un vrai refus se répète.
            week = try await requestWeekByDays(ctx)
        }
        guard let sanitized = week.sanitized else { throw .invalidOutput("Semaine invalide") }
        let finished = await finish(sanitized.days, ctx: ctx)
        let onTarget = await retryOffTargetDays(finished.days, ctx: ctx)
        // Courses au-dessus du plafond : avertissement seulement ; la reprise passe par « Réduire le coût » (spec 027).
        let days = SavedRecipeMatcher.restoreSteps(onTarget, recipes: ctx.recipes)
        let plan = WeekPlanDTO(prepSessions: sanitized.prepSessions, days: days)
        do {
            try PlanStore.saveWeek(
                plan, startDay: startDay, targets: ctx.targets, createdAt: clock.now, today: clock.today,
                pantry: ctx.pantry, hacks: hackUses, in: store
            )
        } catch {
            throw .unexpected("Enregistrement impossible")
        }
        return Self.finalWarnings(
            week.warnings, days: days, constraints: ctx.constraints, unverified: finished.unverified,
            weekCost: Self.weekCost(of: days, ctx: ctx), stockEur: Self.weekStock(of: days, ctx: ctx)
        )
    }

    private func requestWeek(_ ctx: Context) async throws(AIError) -> ValidationResult<WeekPlanDTO> {
        let client = client
        return try await withBudgetRefusalRecovery { budgetScale, feedback in
            var preferences = ctx.preferences
            preferences.weeklyBudgetEur *= budgetScale
            let input = PromptBuilder.weekInput(
                targets: ctx.targets.macros, goal: ctx.goal, preferences: preferences, feedback: feedback,
                pantry: ctx.promptPantry, recipes: ctx.recipes, dayCount: ctx.constraints.dayCount
            )
            let data = try await client.generate(
                kind: .week, instructions: PromptBuilder.systemInstructions(), input: input,
                model: ctx.model, access: ctx.access, onText: ctx.onText
            )
            let result = AIOutputValidator.validate(week: try AIResponseDecoder.decodeWeek(data), constraints: ctx.constraints)
            guard result.isValid else { throw AIError.invalidOutput(String(describing: result.fatal)) }
            return result
        }
    }

    private func requestWeekByDays(_ ctx: Context) async throws(AIError) -> ValidationResult<WeekPlanDTO> {
        var days: [DayPlanDTO] = []
        var warnings: [ValidationIssue] = []
        // Chaque jour reçoit sa part du plafond de la période (spec 003, FR-203).
        let dayCount = ctx.constraints.dayCount
        let dayLimit = ctx.constraints.budgetCeilingEur / Double(dayCount)
        do {
            try await withThrowingTaskGroup(of: ValidationResult<DayPlanDTO>.self) { group in
                for offset in 0..<dayCount {
                    group.addTask {
                        try await self.requestDay(
                            ctx, offset: offset, avoid: [], costLimit: dayLimit,
                            recipes: SavedRecipeMatcher.recipes(ctx.recipes, forDay: offset, dayCount: dayCount)
                        )
                    }
                }
                for try await result in group {
                    if let day = result.sanitized { days.append(day) }
                    warnings.append(contentsOf: result.warnings)
                }
            }
        } catch {
            throw error as? AIError ?? .unexpected(error.localizedDescription)
        }
        // Semaine reconstituée : contrôle global (jours, budget) sans batch cooking.
        var constraints = ctx.constraints
        constraints.batchCooking = false
        constraints.enforceVariety = false
        var result = AIOutputValidator.validate(week: WeekPlanDTO(prepSessions: [], days: days), constraints: constraints)
        guard result.isValid else { throw .invalidOutput(String(describing: result.fatal)) }
        result.warnings = warnings + result.warnings
        if ctx.constraints.batchCooking { result.warnings.append(.batchCookingSkipped) }
        return result
    }

    /// Ingrédients à écouler avec leur code Ciqual, pour les déduire des courses par produit.
    static func resolvedPantry(_ pantry: [IngredientDTO], resolver: NutritionResolver) -> [IngredientDTO] {
        let items = pantry.filter { !$0.name.trimmingCharacters(in: .whitespaces).isEmpty && $0.quantity > 0 }
        // Restes proposés par l'application : code déjà connu ; saisies libres rapprochées de Ciqual.
        let typed = items.filter { $0.foodCode == nil }
        guard !typed.isEmpty else { return items }
        let meal = MealDTO(
            type: .lunch, name: "Stock", ingredients: typed, steps: [], prepMinutes: 0, costEur: 0,
            kcal: 0, proteinG: 0, carbsG: 0, fatG: 0, prepSessionRef: nil, time: nil
        )
        return items.filter { $0.foodCode != nil } + resolver.resolve(meal).meal.ingredients
    }

    // MARK: Jour et repas

    func requestDay(
        _ ctx: Context, offset: Int, avoid: [String], prepSessions: Set<Int> = [], costLimit: Double,
        correction: String? = nil, recipes: [MealDTO] = []
    ) async throws(AIError) -> ValidationResult<DayPlanDTO> {
        var dayConstraints = ctx.constraints
        dayConstraints.costLimitEur = costLimit
        let constraints = dayConstraints
        let client = client
        return try await withBudgetRefusalRecovery { budgetScale, feedback in
            var preferences = ctx.preferences
            preferences.weeklyBudgetEur *= budgetScale
            let input = PromptBuilder.dayInput(
                targets: ctx.targets.macros, goal: ctx.goal, preferences: preferences, dayOffset: offset,
                avoidMealNames: avoid, costLimitEur: costLimit * budgetScale,
                feedback: [correction, feedback].compactMap(\.self).joined(separator: " ").nilIfEmpty,
                pantry: ctx.promptPantry, recipes: recipes
            )
            let data = try await client.generate(
                kind: .day, instructions: PromptBuilder.systemInstructions(), input: input,
                model: ctx.model, access: ctx.access
            )
            let result = AIOutputValidator.validate(
                day: try AIResponseDecoder.decodeDay(data), constraints: constraints,
                expectedOffset: offset, prepSessionIndexes: prepSessions
            )
            guard result.isValid else { throw AIError.invalidOutput(String(describing: result.fatal)) }
            return result
        }
    }

    /// Régénère un jour ; les autres jours restent intacts (US3).
    @discardableResult
    func regenerateDay(
        _ day: DayPlan, profile: Profile, preferences: Preferences, pantry: [IngredientDTO] = [], in store: ModelContext
    ) async throws(AIError) -> [ValidationIssue] {
        guard let plan = day.plan else { throw .unexpected("Jour sans planning") }
        let portions = budgetShare(in: store)
        var ctx = try await context(profile: profile, preferences: preferences, kind: .day)
        ctx = Context(
            access: ctx.access, targets: plan.targets ?? ctx.targets, goal: ctx.goal, preferences: ctx.preferences,
            constraints: perPortion(preferences.constraints(targets: (plan.targets ?? ctx.targets).macros)),
            model: ctx.model,
            resolver: ctx.resolver, oil: ctx.oil,
            // Ingrédients à écouler choisis pour ce jour, sinon ceux de la semaine.
            pantry: pantry.isEmpty ? plan.pantry : Self.resolvedPantry(pantry, resolver: ctx.resolver),
            // Stock reporté envoyé à l'IA comme à la génération (FR-2725), comme sur Android.
            carried: PlanStore.carriedStock(for: plan, in: store)
        )
        applyHacks(PlanHacks.uses(planId: plan.id), to: &ctx)
        let avoid = plan.days.flatMap(\.meals).map(\.name)
        let otherDaysCost = plan.days.filter { $0.persistentModelID != day.persistentModelID }.reduce(0) { $0 + $1.plannedCostEUR }
        let limit = BudgetMath.dayLimit(
            weeklyBudget: Self.periodBudget(preferences, plan: plan, in: store) / portions, tolerance: preferences.tolerance,
            otherDaysCost: otherDaysCost
        )
        let result = try await requestDay(
            ctx, offset: day.offset, avoid: avoid, prepSessions: Set(plan.prepSessions.map(\.index)), costLimit: limit
        )
        guard let sanitized = result.sanitized else { throw .invalidOutput("Jour invalide") }
        let finished = await finish([sanitized], ctx: ctx)
        guard var newDay = finished.days.first else { throw .invalidOutput("Jour invalide") }
        // Spec 018 : coût calculé au-dessus de la part du budget restante, un essai moins cher.
        if Self.cost(of: [newDay]) > limit + 0.01,
           let cheaper = await cheaperDay(than: newDay, limit: limit, avoid: avoid, ctx: ctx) {
            newDay = cheaper
        }
        // Restes choisis pour ce jour : déduits aussi des courses de la semaine.
        for item in ctx.pantry where !pantry.isEmpty {
            let same = plan.pantry.firstIndex { $0.unit == item.unit && TextNormalizer.singular($0.name) == TextNormalizer.singular(item.name) }
            if let same { plan.pantry[same].quantity = max(plan.pantry[same].quantity, item.quantity) } else { plan.pantry.append(item) }
        }
        do { try PlanStore.replaceDay(day, with: newDay, in: store) } catch { throw .unexpected("Enregistrement impossible") }
        let warnings = Self.finalWarnings(
            result.warnings, days: [newDay], constraints: ctx.constraints, unverified: finished.unverified
        )
        return Self.withPlanBudget(warnings, plan: plan, preferences: preferences, macros: ctx.targets.macros, portions: portions, in: store)
    }

    /// Remplace un seul repas par une alternative proche en kcal (US3). Renvoie les avertissements.
    @discardableResult
    func replaceMeal(
        _ meal: Meal, profile: Profile, preferences: Preferences, cravings: [Craving] = [], in store: ModelContext
    ) async throws(AIError) -> [ValidationIssue] {
        guard let day = meal.day, let plan = day.plan else { throw .unexpected("Repas sans planning") }
        let portions = budgetShare(in: store)
        var planContext = try await context(profile: profile, preferences: preferences, kind: .meal)
        applyHacks(PlanHacks.uses(planId: plan.id), to: &planContext)
        let base = planContext
        let targets = plan.targets ?? base.targets
        let others = day.sortedMeals.filter { $0.persistentModelID != meal.persistentModelID }.map(\.dto)
        let otherDaysCost = plan.days.filter { $0.persistentModelID != day.persistentModelID }.reduce(0) { $0 + $1.plannedCostEUR }
        let dayLimit = BudgetMath.dayLimit(
            weeklyBudget: Self.periodBudget(preferences, plan: plan, in: store) / portions, tolerance: preferences.tolerance,
            otherDaysCost: otherDaysCost
        )
        let mealLimit = BudgetMath.mealLimit(dayLimit: dayLimit, otherMealsCost: others.reduce(0) { $0 + $1.costEur })
        let avoid = plan.days.flatMap(\.meals).map(\.name)
        let constraints = perPortion(preferences.constraints(targets: targets.macros, costLimitEur: mealLimit))
        let sessionIndexes = Set(plan.prepSessions.map(\.index))
        let slotTime = meal.time
        let type = meal.type
        let dayOffset = day.offset
        let client = client
        let result: ValidationResult<MealDTO> = try await withBudgetRefusalRecovery { budgetScale, feedback in
            var preferences = base.preferences
            preferences.weeklyBudgetEur *= budgetScale
            let input = PromptBuilder.replaceMealInput(
                targets: targets.macros, goal: base.goal, preferences: preferences, dayOffset: dayOffset,
                existingDayMeals: others, mealTypeToReplace: type, avoidMealNames: avoid,
                costLimitEur: mealLimit * budgetScale, feedback: feedback, cravings: cravings
            )
            let data = try await client.generate(
                kind: .meal, instructions: PromptBuilder.systemInstructions(), input: input,
                model: base.model, access: base.access
            )
            let result = AIOutputValidator.validate(
                meal: try AIResponseDecoder.decodeMeal(data), constraints: constraints, expectedType: type
            )
            guard var sanitized = result.sanitized else { throw AIError.invalidOutput(String(describing: result.fatal)) }
            if let ref = sanitized.prepSessionRef, !sessionIndexes.contains(ref) { sanitized.prepSessionRef = nil }
            // Structure de la journée choisie (spec 026) : le remplaçant garde l'heure de sa case.
            if constraints.dayStructure != nil { sanitized.time = slotTime }
            var checked = result
            checked.sanitized = sanitized
            return checked
        }
        guard let draft = result.sanitized else { throw .invalidOutput("Repas invalide") }
        // Spec 010 : macros Ciqual, portions ajustées aux macros restantes du jour.
        await answerFoodQuestions(for: [draft], ctx: base)
        let (resolved, verified) = resolvedWithParts(draft, resolver: base.resolver)
        let remaining = targets.macros - Totals.planned(others)
        var replacement = PortionAdjuster.adjust([resolved], to: remaining, resolver: base.resolver, oil: base.oil)[0]
        replacement = BudgetHack.applied(to: replacement, hacks: base.hacks)
        // Étapes écrites pour les quantités d'avant ajustement : réécrites par le rédacteur de recettes.
        if !RecipeConsistency.stepsMatch(replacement) { replacement.steps = [] }
        do { try PlanStore.replaceMeal(meal, with: replacement, in: store) } catch { throw .unexpected("Enregistrement impossible") }
        // Spec 018 : coût calculé par l'application ; courses de la semaine signalées au-dessus du plafond.
        let warnings = result.warnings.filter { !$0.isRecomputed } + (verified ? [] : [.unverifiedMeals(count: 1)])
        return Self.withPlanBudget(warnings, plan: plan, preferences: preferences, macros: targets.macros, portions: portions, in: store)
    }

    /// Avertissements d'un changement partiel : plafonds de la part restante (repas, jour) remplacés par les courses
    /// de tout le planning face au plafond de la période (`planBudgetWarnings`).
    static func withPlanBudget(
        _ warnings: [ValidationIssue], plan: WeeklyPlan, preferences: Preferences, macros: MacroTotals, portions: Double,
        in store: ModelContext
    ) -> [ValidationIssue] {
        let kept = warnings.filter { warning in
            if case .overCostLimit = warning { return false }
            return !warning.isBudget
        }
        return kept + planBudgetWarnings(plan, preferences: preferences, macros: macros, portions: portions, in: store)
    }

    /// Courses au-dessus du plafond après génération (spec 027) : repas à venir les plus chers remplacés par moins
    /// cher, sur proposition (« Réduire le coût »). Repas mangés, sautés, recettes sauvegardées et repas de session
    /// gardés. Renvoie les avertissements (budget recalculé).
    @discardableResult
    func reduceCost(
        of plan: WeeklyPlan, profile: Profile, preferences: Preferences, in store: ModelContext
    ) async throws(AIError) -> [ValidationIssue] {
        let portions = budgetShare(in: store)
        var ctx = try await context(profile: profile, preferences: preferences, kind: .meal)
        let targets = plan.targets ?? ctx.targets
        let budget = Self.periodBudget(preferences, plan: plan, in: store) / portions
        ctx.preferences.weeklyBudgetEur = BudgetMath.cents(budget)
        ctx.constraints = perPortion(preferences.constraints(targets: targets.macros))
        ctx.constraints.weeklyBudgetEur = budget
        ctx.constraints.dayCount = plan.days.count
        ctx = Context(
            access: ctx.access, targets: targets, goal: ctx.goal, preferences: ctx.preferences, constraints: ctx.constraints,
            model: ctx.model, resolver: ctx.resolver, oil: ctx.oil, pantry: plan.pantry,
            carried: PlanStore.carriedStock(for: plan, in: store)
        )
        // Recettes sauvegardées : jamais remplacées (FR-2703).
        ctx.recipes = ((try? store.fetch(FetchDescriptor<SavedRecipe>())) ?? []).map(\.dto)
        applyHacks(PlanHacks.uses(planId: plan.id), to: &ctx)
        let days = plan.sortedDays
        let today = clock.today
        // Jours passés et repas cochés gardés (BudgetReduction.isReplaceable).
        let locked = Set(days.flatMap { day in
            day.sortedMeals.enumerated()
                .filter { !BudgetReduction.isReplaceable(status: $0.element.status, day: day.day, today: today) }
                .map { "\(day.offset)-\($0.offset)" }
        })
        let before = days.map(\.dto)
        let after = await retryOverBudgetMeals(before, ctx: ctx, locked: locked)
        for (day, (old, new)) in zip(days, zip(before, after)) where old != new {
            let meals = day.sortedMeals
            for index in meals.indices where index < new.meals.count && old.meals[index] != new.meals[index] {
                // Relu après les appels : repas coché, modifié ou jour passé entre-temps, gardé tel quel.
                let meal = meals[index]
                guard meal.name == old.meals[index].name,
                      BudgetReduction.isReplaceable(status: meal.status, day: day.day, today: clock.today) else { continue }
                do { try PlanStore.replaceMeal(meal, with: new.meals[index], in: store) } catch {
                    throw .unexpected("Enregistrement impossible")
                }
            }
        }
        return AIOutputValidator.budgetWarnings(
            cost: Self.weekCost(of: after, ctx: ctx), constraints: ctx.constraints, stockEur: Self.weekStock(of: after, ctx: ctx)
        )
    }

    /// Budget hebdo ramené aux jours du planning (planning de 3 jours : 3/7 du budget).
    static func periodBudget(_ preferences: Preferences, plan: WeeklyPlan, in store: ModelContext) -> Double {
        preferences.budget(days: plan.days.count, portions: Household.portions(in: store))
    }

    // MARK: Retry

    /// Refus « budget trop bas » de l'IA (spec 008) : nouvel essai avec la raison, puis avec un budget annoncé
    /// doublé. Le coût obtenu reste contrôlé avec le vrai budget : avertissement s'il dépasse, jamais de blocage.
    private func withBudgetRefusalRecovery<T: Sendable>(
        _ operation: @escaping @Sendable (_ budgetScale: Double, _ feedback: String?) async throws -> ValidationResult<T>
    ) async throws(AIError) -> ValidationResult<T> {
        let reason: String
        do throws(AIError) {
            return try await withBudgetRetry { try await operation(1, $0) }
        } catch {
            guard error.isBudgetRefusal, case let .infeasible(text) = error else { throw error }
            reason = text
        }
        let refusal = PromptBuilder.budgetRefusalFeedback(reason: reason)
        do throws(AIError) {
            return try await withBudgetRetry { try await operation(1, $0 ?? refusal) }
        } catch {
            guard error.isBudgetRefusal else { throw error }
        }
        return try await withBudgetRetry { try await operation(2, $0 ?? refusal) }
    }

    /// Coût vérifié après le calcul des prix par l'application (spec 018) : ici, un essai et un nouvel essai
    /// si l'erreur s'y prête.
    private func withBudgetRetry<T: Sendable>(
        _ operation: @escaping @Sendable (String?) async throws -> ValidationResult<T>
    ) async throws(AIError) -> ValidationResult<T> {
        try await withRetry { try await operation(nil) }
    }

    /// Un essai + un nouvel essai si l'erreur s'y prête (research R6).
    private func withRetry<T: Sendable>(_ operation: @Sendable () async throws -> T) async throws(AIError) -> T {
        var lastError = AIError.unexpected("Aucun essai")
        for attempt in 0..<2 {
            do {
                return try await operation()
            } catch {
                let aiError = error as? AIError ?? .unexpected(error.localizedDescription)
                lastError = aiError
                guard aiError.isRetryable, attempt == 0 else { throw aiError }
            }
        }
        throw lastError
    }
}

// Recette sauvegardée à la place d'un repas (spec 014, FR-1410).
extension PlanGenerator {
    /// Remplace un repas par une recette sauvegardée choisie (« Une envie particulière ? », spec 014), sans appel à
    /// l'IA : type et heure de la case gardés, portions ajustées aux macros restantes du jour, coût recalculé. Étapes
    /// gardées si les quantités restent proches, sinon réécrites par le rédacteur de recettes.
    @discardableResult
    func placeRecipe(
        _ recipe: MealDTO, replacing meal: Meal, profile: Profile, preferences: Preferences, in store: ModelContext
    ) throws(AIError) -> [ValidationIssue] {
        guard let day = meal.day, let plan = day.plan else { throw .unexpected("Repas sans planning") }
        guard let targets = plan.targets ?? profile.targets(clock: clock) else { throw .unexpected("Profil invalide") }
        let portions = budgetShare(in: store)
        let resolver = NutritionResolver(cache: matchCache, supplements: preferences.ownedSupplementDetails)
        let oil = Self.allowedOil(preferences.constraints(targets: targets.macros))
        let hacks = Set(PlanHacks.uses(planId: plan.id).filter { $0.value == .applied }.keys)
        let others = day.sortedMeals.filter { $0.persistentModelID != meal.persistentModelID }.map(\.dto)
        var draft = recipe
        draft.type = meal.type
        draft.time = meal.time
        draft.prepSessionRef = nil
        let (resolved, verified) = resolvedWithParts(draft, resolver: resolver)
        let remaining = targets.macros - Totals.planned(others)
        var replacement = PortionAdjuster.adjust([resolved], to: remaining, resolver: resolver, oil: oil)[0]
        replacement = BudgetHack.applied(to: replacement, hacks: hacks)
        replacement.steps = SavedRecipeMatcher.sameIngredients(replacement.ingredients, recipe.ingredients) ? recipe.steps : []
        do { try PlanStore.replaceMeal(meal, with: replacement, in: store) } catch { throw .unexpected("Enregistrement impossible") }
        return Self.withPlanBudget(
            verified ? [] : [.unverifiedMeals(count: 1)], plan: plan, preferences: preferences, macros: targets.macros,
            portions: portions, in: store
        )
    }
}

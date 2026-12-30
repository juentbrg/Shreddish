import Foundation
import SwiftData

/// Écritures du planning : sauvegarde d'une semaine validée, remplacements, liste de courses.
/// Appelé seulement avec des DTO déjà validés (`AIOutputValidator`).
@MainActor
public enum PlanStore {
    /// Dernier planning actif créé.
    public static func currentPlan(in context: ModelContext) -> WeeklyPlan? {
        activePlans(in: context).max { $0.createdAt < $1.createdAt }
    }

    /// Plannings actifs (en cours ou à venir), triés par date de début (spec 006).
    public static func activePlans(in context: ModelContext) -> [WeeklyPlan] {
        let plans = (try? context.fetch(FetchDescriptor<WeeklyPlan>(predicate: #Predicate { $0.isCurrent }))) ?? []
        return plans.sorted { $0.startDay < $1.startDay }
    }

    /// Semaines parcourables dans l'ordre : historique terminé avant le premier planning actif (le plus récent
    /// gagne en cas de chevauchement), puis plannings actifs.
    public static func browsableWeeks(active: [WeeklyPlan], history: [WeeklyPlan]) -> [WeeklyPlan] {
        let sortedActive = active.sorted { $0.startDay < $1.startDay }
        let firstActive = sortedActive.first?.startDay
        var kept: [WeeklyPlan] = []
        for plan in history.sorted(by: { $0.createdAt > $1.createdAt }) where !plan.days.isEmpty {
            if let firstActive, plan.endDay >= firstActive { continue }
            if kept.contains(where: { $0.startDay <= plan.endDay && plan.startDay <= $0.endDay }) { continue }
            kept.append(plan)
        }
        return kept.sorted { $0.startDay < $1.startDay } + sortedActive
    }

    /// Planning affiché par défaut : celui qui contient `today`, sinon le prochain, sinon le plus récent.
    public static func focusPlan(_ plans: [WeeklyPlan], today: LocalDay) -> WeeklyPlan? {
        let sorted = plans.sorted { $0.startDay < $1.startDay }
        return sorted.first { $0.contains(today) }
            ?? sorted.first { $0.startDay > today }
            ?? sorted.last
    }

    /// Enregistre une période validée de `startDay` (aujourd'hui ou plus tard, spec 006) à son dernier jour généré.
    /// Seuls les jours des plannings actifs compris dans la période sont remplacés ; ceux d'avant et d'après restent.
    /// Planning entièrement couvert → historique, intact. Jour remplacé déjà commencé (aujourd'hui) → historique,
    /// journal conservé ; jours futurs remplacés → supprimés. Une seule sauvegarde à la fin : aucun état partiel.
    @discardableResult
    public static func saveWeek(
        _ week: WeekPlanDTO, startDay: LocalDay, targets: NutritionTargets, createdAt: Date, today: LocalDay? = nil,
        pantry: [IngredientDTO] = [], hacks: [String: PlanHacks.Use] = [:], in context: ModelContext
    ) throws -> WeeklyPlan {
        let today = today ?? startDay
        let endDay = startDay.adding(days: max(week.days.map(\.dayOffset).max() ?? 6, 0))
        // Aujourd'hui remplacé : repas déjà cochés et extras repris dans le nouveau planning (journal visible).
        let startedToday = startDay <= today && today <= endDay
            ? activePlans(in: context).flatMap(\.days).filter { $0.day == today } : []
        // Écarts notés aujourd'hui sans planning (FR-018e) : repris aussi.
        let freeToday = startDay <= today && today <= endDay ? freeDays(in: context).filter { $0.day == today } : []
        for plan in activePlans(in: context) {
            carve(plan, from: startDay, to: endDay, today: today, in: context)
            if plan.isCurrent, plan.endDay < today { plan.isCurrent = false }
        }

        let plan = WeeklyPlan(startDay: startDay, createdAt: createdAt, targets: targets, prepSessions: week.prepSessions)
        plan.pantry = pantry
        context.insert(plan)
        // Astuces du planning (FR-2718) avant la liste de courses.
        PlanHacks.store(hacks, planId: plan.id)
        for dayDTO in week.days {
            let day = DayPlan(day: startDay.adding(days: dayDTO.dayOffset), offset: dayDTO.dayOffset)
            plan.days.append(day)
            for (index, mealDTO) in sortedMeals(dayDTO.meals).enumerated() {
                day.meals.append(Meal(dto: mealDTO, order: index))
            }
        }
        if let target = plan.days.first(where: { $0.day == today }) {
            for source in startedToday + freeToday { carryLogged(from: source, to: target, in: context) }
            for day in freeToday { context.delete(day) }
        }
        rebuildShoppingList(for: plan, in: context)
        try context.save()
        return plan
    }

    /// Repas déjà mangés ou sautés et extras de `source` repris dans `target` ; un repas prévu de `target` du même
    /// type qu'un repas repris est supprimé (petit-déjeuner mangé : pas de second petit-déjeuner). Rangs recalculés.
    static func carryLogged(from source: DayPlan, to target: DayPlan, in context: ModelContext) {
        let logged = source.sortedMeals.filter { $0.status != .planned }
        let extras = source.extras
        guard !logged.isEmpty || !extras.isEmpty else { return }
        var types = Dictionary(logged.map { ($0.type, 1) }, uniquingKeysWith: +)
        for meal in target.sortedMeals where meal.status == .planned {
            guard let count = types[meal.type], count > 0 else { continue }
            types[meal.type] = count - 1
            target.meals.removeAll { $0.persistentModelID == meal.persistentModelID }
            context.delete(meal)
        }
        let loggedIDs = Set(logged.map(\.persistentModelID))
        source.meals.removeAll { loggedIDs.contains($0.persistentModelID) }
        source.extras = []
        target.meals.append(contentsOf: logged)
        target.extras.append(contentsOf: extras)
        let ordered = target.meals.sorted {
            ($0.type.sortIndex, $0.status == .planned ? 1 : 0, $0.order) < ($1.type.sortIndex, $1.status == .planned ? 1 : 0, $1.order)
        }
        for (index, meal) in ordered.enumerated() { meal.order = index }
    }

    /// Retire d'un planning actif les jours de `start...end`. Jours d'après la période séparés dans leur propre
    /// planning si des jours la précèdent, sinon le planning repart de son premier jour restant.
    private static func carve(_ plan: WeeklyPlan, from start: LocalDay, to end: LocalDay, today: LocalDay, in context: ModelContext) {
        let covered = plan.days.filter { start <= $0.day && $0.day <= end }
        guard !covered.isEmpty else { return }
        guard covered.count < plan.days.count else {
            plan.isCurrent = false
            return
        }
        dropCancelledSessions(of: plan, covered: covered, today: today)
        let coveredIDs = Set(covered.map(\.persistentModelID))
        plan.days.removeAll { coveredIDs.contains($0.persistentModelID) }
        let started = covered.filter { $0.day <= today }
        if !started.isEmpty {
            let archive = sibling(of: plan, in: context)
            archive.isCurrent = false
            for day in started { archive.days.append(day) }
            keepOwnSessions(archive)
            rebase(archive)
            rebuildShoppingList(for: archive, in: context)
        }
        for day in covered where day.day > today { context.delete(day) }

        let tail = plan.days.filter { $0.day > end }
        if !tail.isEmpty, plan.days.contains(where: { $0.day < start }) {
            let next = sibling(of: plan, in: context)
            next.pantry = plan.pantry
            let tailIDs = Set(tail.map(\.persistentModelID))
            plan.days.removeAll { tailIDs.contains($0.persistentModelID) }
            for day in tail { next.days.append(day) }
            keepOwnSessions(next)
            rebase(next)
            rebuildShoppingList(for: next, in: context)
        }
        keepOwnSessions(plan)
        rebase(plan)
        rebuildShoppingList(for: plan, in: context)
    }

    /// Planning vide aux mêmes cibles, même date de création et mêmes rangs de jours que `plan` ; sessions de batch
    /// cooking reprises, puis triées par `keepOwnSessions` une fois les jours répartis.
    private static func sibling(of plan: WeeklyPlan, in context: ModelContext) -> WeeklyPlan {
        let sibling = WeeklyPlan(startDay: plan.startDay, createdAt: plan.createdAt, targetsData: plan.targetsData)
        sibling.prepSessions = plan.prepSessions
        PlanHacks.store(PlanHacks.uses(planId: plan.id), planId: sibling.id)
        context.insert(sibling)
        return sibling
    }

    /// Jour de cuisine remplacé avant d'avoir eu lieu : ses repas des autres jours ne sont plus à réchauffer, leur recette
    /// complète est à réécrire.
    private static func dropCancelledSessions(of plan: WeeklyPlan, covered: [DayPlan], today: LocalDay) {
        let days = Set(covered.map(\.day).filter { $0 > today })
        let cancelled = Set(plan.prepSessions.filter { days.contains(plan.startDay.adding(days: $0.dayOffset)) }.map(\.index))
        guard !cancelled.isEmpty else { return }
        for meal in plan.days.flatMap(\.meals) where meal.status == .planned && meal.prepSessionRef.map(cancelled.contains) == true {
            meal.prepSessionRef = nil
            meal.steps = []
        }
    }

    /// Planning découpé : chaque session de batch cooking reste dans le planning qui contient son jour de cuisine
    /// (avant `rebase`, rangs encore comptés depuis le premier jour d'origine).
    private static func keepOwnSessions(_ plan: WeeklyPlan) {
        let days = Set(plan.days.map(\.day))
        plan.prepSessions = plan.prepSessions.filter { days.contains(plan.startDay.adding(days: $0.dayOffset)) }
    }

    /// Premier jour du planning recalé sur son premier jour restant ; rangs et sessions de batch cooking décalés.
    private static func rebase(_ plan: WeeklyPlan) {
        guard let first = plan.days.map(\.day).min(), first > plan.startDay else { return }
        let shift = first.days(since: plan.startDay)
        plan.startDayKey = first.key
        for day in plan.days { day.offset -= shift }
        plan.prepSessions = plan.prepSessions.compactMap { session in
            var session = session
            session.dayOffset -= shift
            return session.dayOffset >= 0 ? session : nil
        }
    }

    /// Remplace les repas prévus d'un jour (régénération) ; repas déjà mangés ou sautés et extras conservés.
    /// Un nouveau repas du même type qu'un repas gardé est écarté (déjeuner mangé : pas de second déjeuner).
    public static func replaceDay(_ day: DayPlan, with dto: DayPlanDTO, in context: ModelContext) throws {
        let kept = day.sortedMeals.filter { $0.status != .planned }
        for meal in day.meals where meal.status == .planned { context.delete(meal) }
        var keptTypes = Dictionary(kept.map { ($0.type, 1) }, uniquingKeysWith: +)
        let fresh = sortedMeals(dto.meals).filter { meal in
            guard let count = keptTypes[meal.type], count > 0 else { return true }
            keptTypes[meal.type] = count - 1
            return false
        }
        let new = fresh.map { Meal(dto: $0, order: 0) }
        day.meals = kept + new
        // Rang par type de repas, puis gardés avant nouveaux.
        let ordered = (kept.map { ($0, 0) } + new.map { ($0, 1) })
            .sorted { ($0.0.type.sortIndex, $0.1) < ($1.0.type.sortIndex, $1.1) }
        for (index, entry) in ordered.enumerated() { entry.0.order = index }
        if let plan = day.plan { rebuildShoppingList(for: plan, in: context) }
        try context.save()
    }

    /// Remplace un repas : nouveau repas au même rang, statut `planned`.
    @discardableResult
    public static func replaceMeal(_ meal: Meal, with dto: MealDTO, in context: ModelContext) throws -> Meal? {
        guard let day = meal.day else { return nil }
        let order = meal.order
        day.meals.removeAll { $0.persistentModelID == meal.persistentModelID }
        context.delete(meal)
        let replacement = Meal(dto: dto, order: order)
        day.meals.append(replacement)
        if let plan = day.plan { rebuildShoppingList(for: plan, in: context) }
        try context.save()
        return replacement
    }

    /// Repas modifié par l'utilisateur (spec 017) : contenu remplacé, courses recalculées.
    public static func updateMeal(_ meal: Meal, with dto: MealDTO, in context: ModelContext) throws {
        meal.apply(dto)
        meal.typeRaw = dto.type.rawValue
        if let plan = meal.day?.plan { rebuildShoppingList(for: plan, in: context) }
        try context.save()
    }

    /// Reconstruit la liste de courses depuis le planning (spec 027, FR-2727) : lignes cochées gardées telles
    /// qu'achetées (quantité, paquets, prix), même si leurs repas sont mangés ou retirés ; seules les lignes non
    /// cochées sont recalculées, pour ce que les achats ne couvrent pas.
    public static func rebuildShoppingList(for plan: WeeklyPlan, in context: ModelContext) {
        // Courses validées : liste figée telle qu'achetée (spec 019).
        guard !isShoppingValidated(plan, in: context) else { return }
        let lines = unboughtLines(for: plan, in: context)
        let bought = plan.shoppingItems.filter(\.isChecked)
        for item in plan.shoppingItems where !item.isChecked { context.delete(item) }
        plan.shoppingItems = bought
        for line in lines {
            plan.shoppingItems.append(ShoppingItem(line: line, isChecked: false))
        }
    }

    /// Lignes à acheter en plus des lignes cochées (FR-2727). Article coché enregistré sous une ancienne clé
    /// (spec 020 : « tomate concassee en conserve » devenu « tomates conserve ») : rattaché à sa clé actuelle.
    static func unboughtLines(for plan: WeeklyPlan, in context: ModelContext) -> [ShoppingLine] {
        let lines = shoppingLines(for: plan, in: context)
        let keys = Set(lines.map(\.key))
        let bought = plan.shoppingItems.filter(\.isChecked).map { item in
            var line = item.line
            if !keys.contains(line.key),
               let current = ShoppingListBuilder.currentKey(of: item.name, unit: item.unit, aisle: item.aisle) {
                line.key = current
            }
            return line
        }
        return ShoppingListBuilder.remaining(lines, bought: bought, accepted: PlanHacks.accepted(planId: plan.id))
    }

    /// Lignes de courses. Avant validation, repas déjà mangés ou sautés retirés (spec 019) ; `allMeals` : tous
    /// les repas (coût de la semaine comparé au budget, stock consommé). `carried` : stock entrant déjà connu.
    static func shoppingLines(
        for plan: WeeklyPlan, in context: ModelContext, allMeals: Bool = false, carried: [IngredientDTO]? = nil
    ) -> [ShoppingLine] {
        let owned = (try? context.fetch(FetchDescriptor<Preferences>()))?.first?.supplementList ?? []
        // Stock consommé (`carried` connu) : repas sautés exclus, leurs ingrédients restent chez soi (FR-2725).
        let meals = plan.days.flatMap(\.meals).filter {
            carried != nil ? $0.status != .skipped : allMeals || $0.status == .planned
        }
        let ingredients = meals.flatMap(\.ingredients)
        return ShoppingListBuilder.build(
            from: Household.scaled(ingredients, portions: Household.portions(in: context)), owned: owned,
            pantry: plan.pantry + (carried ?? carriedStock(for: plan, in: context)), accepted: PlanHacks.accepted(planId: plan.id)
        )
    }

    /// Courses des plannings actifs recalculées (foyer modifié), coches conservées.
    public static func rebuildActiveShoppingLists(in context: ModelContext) {
        for plan in activePlans(in: context) { rebuildShoppingList(for: plan, in: context) }
        try? context.save()
    }

    /// Reconstruit une liste faite par une version antérieure (ex. œufs en double avant la spec 012).
    public static func rebuildStaleShoppingList(for plan: WeeklyPlan, in context: ModelContext) {
        guard !isShoppingValidated(plan, in: context) else { return }
        // Lignes cochées hors comparaison : achats figés (FR-2727).
        let lines = unboughtLines(for: plan, in: context)
        let open = plan.shoppingItems.filter { !$0.isChecked }
        // Planning actif : quantités (repas mangés, spec 019) et prix (table mise à jour) aussi comparés ;
        // historique figé.
        let values = lines.map { "\($0.key)=\($0.totalQuantity)=\($0.costEur)" }.sorted()
        let stale = lines.map(\.key).sorted() != open.map(\.key).sorted()
            || (plan.isCurrent && values != open.map { "\($0.key)=\($0.totalQuantity)=\($0.costEUR)" }.sorted())
        if stale { rebuildShoppingList(for: plan, in: context) }
    }

    public static func isShoppingValidated(_ plan: WeeklyPlan, in context: ModelContext) -> Bool {
        ShoppingValidation.find(planID: plan.id, in: context) != nil
    }

    /// Ticket de tous les repas du planning, mangés compris : coût de la semaine face au budget (spec 019).
    /// Mémorisé tant que ses entrées ne changent pas (lu dans le corps des vues, coûteux à recalculer).
    public static func fullShoppingSummary(for plan: WeeklyPlan, in context: ModelContext) -> ShoppingSummary {
        let key = summaryKey(for: plan, in: context)
        if let cached = summaryMemo.value(for: key) { return cached }
        let summary = ShoppingListBuilder.summary(
            shoppingLines(for: plan, in: context, allMeals: true), accepted: PlanHacks.accepted(planId: plan.id)
        )
        summaryMemo.store(summary, for: key)
        return summary
    }

    /// Montant comparé au ticket de caisse. Courses validées : la liste telle qu'achetée. Sinon tous les repas : la liste
    /// affichée se vide au fil des repas mangés, un ticket saisi en fin de semaine paraîtrait bien trop cher.
    public static func receiptEstimate(for plan: WeeklyPlan, in context: ModelContext) -> Double {
        let listed = plan.shoppingSummary.checkoutEur
        guard !isShoppingValidated(plan, in: context) else { return listed }
        return max(listed, fullShoppingSummary(for: plan, in: context).checkoutEur)
    }

    private static let summaryMemo = Memo<Int, ShoppingSummary>(capacity: 16)

    /// Empreinte des entrées du ticket, sans lecture en base : ingrédients de tous les repas, et articles de la
    /// liste (quantités, prix). La liste est reconstruite à chaque changement du foyer, des compléments
    /// possédés, des ingrédients à écouler ou des restes du planning précédent : ses articles en portent la trace.
    private static func summaryKey(for plan: WeeklyPlan, in context: ModelContext) -> Int {
        // Relations sans ordre : somme des empreintes de chaque élément, indépendante de l'ordre de lecture.
        var meals = 0
        for day in plan.days {
            for meal in day.meals {
                // Tous les octets : le hachage de `Data` peut se limiter au début (quantités plus loin).
                var hasher = Hasher()
                hasher.combine(day.dayKey)
                hasher.combine(meal.order)
                meal.ingredientsData.withUnsafeBytes { hasher.combine(bytes: $0) }
                meals &+= hasher.finalize()
            }
        }
        var items = 0
        for item in plan.shoppingItems {
            var hasher = Hasher()
            hasher.combine(item.key)
            hasher.combine(item.totalQuantity)
            hasher.combine(item.costEUR)
            items &+= hasher.finalize()
        }
        var hasher = Hasher()
        hasher.combine(plan.id)
        hasher.combine(PlanHacks.accepted(planId: plan.id).sorted())
        plan.pantryData?.withUnsafeBytes { hasher.combine(bytes: $0) }
        hasher.combine(meals)
        hasher.combine(items)
        return hasher.finalize()
    }

    /// Repas prévus des plannings actifs remis aux prix de la table (mise à jour de `prices.json`, spec 018) ;
    /// repas mangés ou sautés et historique inchangés. Renvoie le nombre de repas modifiés.
    @discardableResult
    public static func repriceActivePlans(in context: ModelContext, today: LocalDay? = nil) -> Int {
        let owned = (try? context.fetch(FetchDescriptor<Preferences>()))?.first?.ownedSupplementDetails ?? []
        let resolver = NutritionResolver(cache: InMemoryFoodMatchCache(), supplements: owned)
        var changed = 0
        let plans = activePlans(in: context).filter { plan in today.map { plan.endDay >= $0 } ?? true }
        for plan in plans {
            // Achats malins appliqués d'office (FR-2718) : prix du produit acheté gardé.
            let hacks = Set(PlanHacks.uses(planId: plan.id).filter { $0.value == .applied }.keys)
            for meal in plan.days.flatMap(\.meals) where meal.status == .planned {
                var dto = meal.dto
                dto.ingredients = dto.ingredients.map { $0.foodCode == nil ? $0 : resolver.priced($0) }
                let ingredients = BudgetHack.applied(to: dto, hacks: hacks).ingredients
                let cost = BudgetMath.cents(ingredients.reduce(0) { $0 + $1.costEur })
                guard ingredients != meal.ingredients || cost != meal.costEUR else { continue }
                meal.ingredientsData = (try? JSONEncoder().encode(ingredients)) ?? meal.ingredientsData
                meal.costEUR = cost
                changed += 1
            }
        }
        return changed
    }

    /// Supprime un planning et tout ce qui en dépend (jours, repas, extras du journal, courses).
    public static func deletePlan(_ plan: WeeklyPlan, in context: ModelContext) throws {
        let planID = plan.id
        try? context.delete(model: ShoppingValidation.self, where: #Predicate { $0.planID == planID })
        context.delete(plan)
        try context.save()
        // Restes reportés depuis ce planning : courses suivantes recalculées.
        rebuildActiveShoppingLists(in: context)
    }

    private static func sortedMeals(_ meals: [MealDTO]) -> [MealDTO] {
        meals.enumerated()
            .sorted { ($0.element.type.sortIndex, $0.offset) < ($1.element.type.sortIndex, $1.offset) }
            .map(\.element)
    }

    /// Recettes des repas prévus à partir de `today` dont les étapes ne citent pas les quantités du repas :
    /// effacées pour être réécrites. Renvoie le nombre de recettes effacées.
    @discardableResult
    public static func clearStaleRecipes(from today: LocalDay, in context: ModelContext) -> Int {
        var cleared = 0
        for day in activePlans(in: context).flatMap(\.days) where day.day >= today {
            for meal in day.meals where meal.status == .planned && !RecipeConsistency.stepsMatch(meal.dto) {
                meal.steps = []
                cleared += 1
            }
        }
        if cleared > 0 { try? context.save() }
        return cleared
    }

    /// Nettoyage au lancement : tirets cadratins des textes déjà générés, ancien modèle IA par défaut.
    /// Courses des plannings terminés ou en historique figées (spec 019) : déjà faites, et la semaine suivante
    /// déduit leurs restes cochés. Renvoie le nombre de listes figées.
    @discardableResult
    public static func validatePastShopping(today: LocalDay, in context: ModelContext) -> Int {
        var count = 0
        for plan in (try? context.fetch(FetchDescriptor<WeeklyPlan>())) ?? []
        where (!plan.isCurrent || plan.endDay < today) && !isShoppingValidated(plan, in: context) {
            context.insert(ShoppingValidation(planID: plan.id, validatedAt: plan.startDay.startDate(calendar: .current)))
            count += 1
        }
        return count
    }

    public static func cleanUpStoredData(in context: ModelContext, today: LocalDay? = nil) {
        if let today { validatePastShopping(today: today, in: context) }
        cleanMealTexts(in: context)
        repriceActivePlans(in: context, today: today)
        cleanPlansAndLists(in: context)
        for preferences in (try? context.fetch(FetchDescriptor<Preferences>())) ?? [] {
            preferences.upgradeLegacyDefaultModel()
        }
        if context.hasChanges { try? context.save() }
    }

    private static func cleanData(_ data: Data) -> Data {
        String(data: data, encoding: .utf8).map { Data(TextNormalizer.withoutDashes($0).utf8) } ?? data
    }

    /// Noms, étapes et ingrédients sans tiret cadratin.
    private static func cleanMealTexts(in context: ModelContext) {
        let clean = TextNormalizer.withoutDashes
        for meal in (try? context.fetch(FetchDescriptor<Meal>())) ?? [] {
            if clean(meal.name) != meal.name { meal.name = clean(meal.name) }
            let steps = meal.steps.map(clean)
            if steps != meal.steps { meal.steps = steps }
            let ingredients = cleanData(meal.ingredientsData)
            if ingredients != meal.ingredientsData { meal.ingredientsData = ingredients }
        }
    }

    /// Sessions de batch cooking, listes de courses d'anciennes versions, articles et extras nettoyés.
    private static func cleanPlansAndLists(in context: ModelContext) {
        let clean = TextNormalizer.withoutDashes
        for plan in (try? context.fetch(FetchDescriptor<WeeklyPlan>())) ?? [] {
            let sessions = cleanData(plan.prepSessionsData)
            if sessions != plan.prepSessionsData { plan.prepSessionsData = sessions }
            rebuildStaleShoppingList(for: plan, in: context)
        }
        for item in (try? context.fetch(FetchDescriptor<ShoppingItem>())) ?? [] { item.cleanUp(with: clean) }
        for extra in (try? context.fetch(FetchDescriptor<ExtraEntry>())) ?? [] where clean(extra.name) != extra.name {
            extra.name = clean(extra.name)
        }
    }
}

import Foundation
import SwiftData

/// Contenu partagé avec iCloud (spec 039) : liste fermée, champ par champ. Jamais de donnée de santé ni du corps : profil,
/// cibles, pesées, mensurations, photos, eau, repas mangés ou sautés, écarts, allergies, régimes, compléments, jeûne,
/// entraînement et foyer restent sur l'appareil. Tout champ ajouté ici doit l'être aussi dans `CloudMirrorTests`.
@MainActor
public struct CloudMirror {
    /// Semaines terminées gardées dans iCloud, le temps des dernières coches.
    static let pastDays = 7

    let context: ModelContext
    let today: LocalDay
    /// Cibles de cet appareil, posées sur les semaines reçues : celles de l'autre ne voyagent pas.
    let targets: NutritionTargets
    /// Stock tenu à la main et achats malins.
    let defaults: UserDefaults

    public init(context: ModelContext, today: LocalDay, targets: NutritionTargets, defaults: UserDefaults = ManualStock.store) {
        self.context = context
        self.today = today
        self.targets = targets
        self.defaults = defaults
    }

    struct SharedMeal: Codable, Equatable {
        var type: String, name: String, time: String?, session: Int?
        var ingredients: [IngredientDTO], steps: [String], prepMinutes: Int
        /// Valeurs du plat, pour une portion.
        var kcal: Double, protein: Double, carbs: Double, fat: Double
    }

    /// Prix à part : recalculés par chaque version de l'app, ils ne doivent pas passer pour une modification du repas.
    struct SharedCost: Codable, Equatable {
        var meal: Double, ingredients: [Double], unitPrices: [Double?]
    }

    struct SharedReceipt: Codable, Equatable { var amount: Double, date: Date }

    // MARK: Lecture de l'appareil

    /// Documents de l'appareil. `known` : déjà synchronisés (une semaine remplacée le reste jusqu'à sa fin). Une lecture en
    /// échec arrête tout : une base illisible ne doit jamais passer pour des suppressions.
    public func snapshot(known: Set<String>) throws -> [String: CloudFields] {
        var result: [String: CloudFields] = [:]
        let validations = try context.fetch(FetchDescriptor<ShoppingValidation>())
        let receipts = try context.fetch(FetchDescriptor<ShoppingReceipt>())
        for plan in try context.fetch(FetchDescriptor<WeeklyPlan>()) {
            let name = Self.planName(plan.id)
            guard plan.isCurrent || known.contains(name), plan.endDay >= today.adding(days: -Self.pastDays) else { continue }
            var fields = planFields(plan)
            fields["validated"] = validations.first { $0.planID == plan.id }.map { Self.json($0.validatedAt) }
            fields["paid"] = receipts.filter { $0.planID == plan.id }.max { $0.recordedAt < $1.recordedAt }
                .map { Self.json(SharedReceipt(amount: $0.amountEUR, date: $0.recordedAt)) }
            result[name] = fields
        }
        for recipe in try context.fetch(FetchDescriptor<SavedRecipe>()) {
            let dto = recipe.dto
            result[Self.recipeName(recipe.id)] = [
                "content": Self.json(Self.meal(dto)), "cost": Self.json(Self.cost(dto)),
                "saved": Self.json(recipe.savedAt), "queued": Self.json(recipe.isQueued),
            ]
        }
        if let preferences = try context.fetch(FetchDescriptor<Preferences>()).first { result["taste"] = tasteFields(preferences) }
        result["stock"] = Dictionary(uniqueKeysWithValues: ManualStock.items(in: defaults).map { ("item:\($0.id.uuidString)", Self.json($0)) })
            .merging(ManualStock.removals(in: defaults).map { ("removed:\($0.key)", Self.json($0.value)) }) { first, _ in first }
        return result
    }

    private func planFields(_ plan: WeeklyPlan) -> CloudFields {
        var fields: CloudFields = [
            "start": Self.json(plan.startDayKey), "created": Self.json(plan.createdAt), "current": Self.json(plan.isCurrent),
            "sessions": Self.json(plan.prepSessions), "pantry": Self.json(plan.pantry.map(Self.unpriced)),
            "hacks": Self.json(PlanHacks.uses(planId: plan.id, in: defaults).mapValues(\.rawValue)),
        ]
        for day in plan.days {
            let meals = day.meals.sorted { $0.order < $1.order }.map(\.dto)
            fields["day:\(day.dayKey)"] = Self.json(meals.map(Self.meal))
            fields["cost:\(day.dayKey)"] = Self.json(meals.map(Self.cost))
        }
        for item in plan.shoppingItems where item.isChecked { fields["tick:\(item.key)"] = Self.json(true) }
        return fields
    }

    /// Valeur d'origine jamais envoyée : un appareil neuf activé le premier n'efface pas les réglages d'un autre. Listes, un
    /// champ par aliment : deux listes différentes s'ajoutent.
    private func tasteFields(_ preferences: Preferences) -> CloudFields {
        let initial = Preferences()
        var fields: CloudFields = [:]
        func add<T: Codable & Equatable>(_ key: String, _ path: KeyPath<Preferences, T>) {
            if preferences[keyPath: path] != initial[keyPath: path] { fields[key] = Self.json(preferences[keyPath: path]) }
        }
        add("budget", \.weeklyBudget)
        add("tolerance", \.tolerance)
        add("prepMinutes", \.maxPrepMinutes)
        add("batch", \.batchCooking)
        add("availability", \.availability.rawValue)
        for (prefix, path) in Self.tasteLists {
            for item in preferences[keyPath: path] { fields[prefix + item] = Self.json(true) }
        }
        return fields
    }

    private static let tasteLists: [(prefix: String, path: ReferenceWritableKeyPath<Preferences, [String]>)] = [
        ("liked:", \.likedFoods), ("disliked:", \.excludedFoods), ("equipment:", \.equipment),
    ]

    // MARK: Écriture sur l'appareil

    /// Écrit les changements reçus, une seule sauvegarde à la fin. Un repas mangé ou sauté ici n'est jamais modifié.
    public func apply(_ changes: [String: CloudChange]) throws {
        var plans: [(plan: WeeklyPlan, fields: CloudFields, changed: Set<String>)] = []
        for (name, change) in changes.sorted(by: { $0.key < $1.key }) {
            if let id = Self.id(name, prefix: "plan-") {
                let existing = try plan(id)
                switch change {
                case .delete: if let existing { try remove(existing) }
                case .update(let fields, let changed):
                    guard !changed.isEmpty, let plan = existing ?? newPlan(id, fields) else { continue }
                    plans.append((plan, fields, changed))
                }
            } else if let id = Self.id(name, prefix: "recipe-") {
                try applyRecipe(id, change)
            } else if case .update(let fields, let changed) = change, !changed.isEmpty {
                if name == "taste" { try applyTaste(fields, changed) }
                if name == "stock" { applyStock(fields) }
            }
        }
        try applyPlans(plans)
        try context.save()
    }

    private func applyPlans(_ plans: [(plan: WeeklyPlan, fields: CloudFields, changed: Set<String>)]) throws {
        for (plan, fields, changed) in plans { applyHeader(plan, fields, changed) }
        // Jours retirés d'abord : une semaine découpée rend ses jours avant que l'autre les prenne.
        for (plan, fields, changed) in plans {
            for key in changed where fields[key] == nil {
                guard let day = Self.dayKey(key).flatMap({ key in plan.days.first { $0.dayKey == key } }), !Self.isLogged(day) else { continue }
                drop(day, from: plan)
            }
        }
        for (plan, fields, changed) in plans.sorted(by: { $0.plan.createdAt < $1.plan.createdAt }) {
            let keys = Set(changed.compactMap { Self.dayKey($0.replacing("cost:", with: "day:")) })
            for key in keys.sorted() {
                guard let meals = Self.value([SharedMeal].self, fields["day:\(key)"]) else { continue }
                let costs = Self.value([SharedCost].self, fields["cost:\(key)"]) ?? []
                try applyDay(key, meals.enumerated().map { Self.dto($1, cost: costs.indices.contains($0) ? costs[$0] : nil) }, to: plan)
            }
            for day in plan.days { day.offset = day.day.days(since: plan.startDay) }
            // Première synchro : tous ses jours déjà pris par une semaine plus récente ici, rien à afficher.
            if plan.isCurrent, plan.days.isEmpty, fields.keys.contains(where: { $0.hasPrefix("day:") }) { plan.isCurrent = false }
        }
        for (plan, fields, changed) in plans.sorted(by: { $0.plan.startDayKey < $1.plan.startDayKey }) {
            rebuildList(of: plan)
            applyShopping(plan, fields, changed)
        }
    }

    private func plan(_ id: UUID) throws -> WeeklyPlan? {
        try context.fetch(FetchDescriptor<WeeklyPlan>(predicate: #Predicate { $0.id == id })).first
    }

    /// Semaine inconnue ici : créée, sauf si elle est déjà remplacée ou terminée ailleurs.
    private func newPlan(_ id: UUID, _ fields: CloudFields) -> WeeklyPlan? {
        guard let start = Self.value(Int.self, fields["start"]), let created = Self.value(Date.self, fields["created"]),
              Self.value(Bool.self, fields["current"]) == true else { return nil }
        let plan = WeeklyPlan(startDay: LocalDay(key: start), createdAt: created, targets: targets, prepSessions: [])
        plan.id = id
        context.insert(plan)
        return plan
    }

    private func applyHeader(_ plan: WeeklyPlan, _ fields: CloudFields, _ changed: Set<String>) {
        if changed.contains("start"), let start = Self.value(Int.self, fields["start"]) { plan.startDayKey = start }
        if changed.contains("current"), let current = Self.value(Bool.self, fields["current"]) { plan.isCurrent = current }
        if changed.contains("sessions"), let sessions = Self.value([PrepSessionDTO].self, fields["sessions"]) { plan.prepSessions = sessions }
        if changed.contains("pantry"), let pantry = Self.value([IngredientDTO].self, fields["pantry"]) { plan.pantry = pantry }
        if changed.contains("hacks"), let hacks = Self.value([String: String].self, fields["hacks"]) {
            PlanHacks.store(hacks.compactMapValues(PlanHacks.Use.init(rawValue:)), planId: plan.id, in: defaults)
        }
    }

    /// Un jour n'appartient qu'à une semaine active : la plus récente le garde, avec le journal déjà noté ici.
    private func applyDay(_ key: Int, _ meals: [MealDTO], to plan: WeeklyPlan) throws {
        if let day = plan.days.first(where: { $0.dayKey == key }) { return update(day, with: meals) }
        let others = try context.fetch(FetchDescriptor<DayPlan>(predicate: #Predicate { $0.dayKey == key }))
            .filter { $0.plan?.id != plan.id }
        if plan.isCurrent, others.contains(where: { $0.plan.map { $0.isCurrent && Self.isNewer($0, than: plan) } ?? false }) { return }
        let day = DayPlan(day: LocalDay(key: key), offset: 0)
        plan.days.append(day)
        update(day, with: meals)
        guard plan.isCurrent else { return }
        for other in others {
            PlanStore.carryLogged(from: other, to: day, in: context)
            guard let owner = other.plan else {
                context.delete(other)
                continue
            }
            guard owner.isCurrent else { continue }
            drop(other, from: owner)
            if owner.days.isEmpty { owner.isCurrent = false }
        }
    }

    private static func isNewer(_ lhs: WeeklyPlan, than rhs: WeeklyPlan) -> Bool {
        (lhs.createdAt, lhs.id.uuidString) > (rhs.createdAt, rhs.id.uuidString)
    }

    /// Repas modifiés sur place (fiche ouverte intacte) ; un repas déjà mangé ou sauté tient la place de celui du même type.
    private func update(_ day: DayPlan, with meals: [MealDTO]) {
        let logged = day.meals.filter { $0.status != .planned }
        var incoming = meals
        for meal in logged {
            let index = incoming.firstIndex { $0.type == meal.type && $0.name == meal.name } ?? incoming.firstIndex { $0.type == meal.type }
            if let index { incoming.remove(at: index) }
        }
        var planned = day.meals.filter { $0.status == .planned }.sorted { $0.order < $1.order }
        while planned.count > incoming.count {
            let extra = planned.removeLast()
            Self.load(extra)
            day.meals.removeAll { $0.persistentModelID == extra.persistentModelID }
            context.delete(extra)
        }
        for (index, dto) in incoming.enumerated() {
            guard index < planned.count else {
                let meal = Meal(dto: dto, order: 0)
                day.meals.append(meal)
                planned.append(meal)
                continue
            }
            let meal = planned[index]
            guard meal.dto != dto else { continue }
            meal.apply(dto)
            meal.typeRaw = dto.type.rawValue
            meal.time = dto.time
            meal.prepSessionRef = dto.prepSessionRef
        }
        guard !logged.isEmpty else {
            for (index, meal) in planned.enumerated() where meal.order != index { meal.order = index }
            return
        }
        let ordered = (logged.map { ($0, 0) } + planned.map { ($0, 1) })
            .sorted { ($0.0.type.sortIndex, $0.1, $0.0.order) < ($1.0.type.sortIndex, $1.1, $1.0.order) }
        for (index, entry) in ordered.enumerated() { entry.0.order = index }
    }

    private static func isLogged(_ day: DayPlan) -> Bool {
        !day.extras.isEmpty || day.meals.contains { $0.status != .planned }
    }

    /// Liste recalculée seulement si elle change : deux personnes font les courses en même temps.
    private func rebuildList(of plan: WeeklyPlan) {
        for item in plan.shoppingItems { _ = (item.line, item.isChecked) }
        PlanStore.rebuildStaleShoppingList(for: plan, in: context)
    }

    /// Page ou feuille ouverte sur un élément supprimé par l'autre appareil : SwiftData arrête l'app s'il lit ensuite une
    /// valeur jamais chargée. Tout est donc lu avant de supprimer.
    private static func load(_ meal: Meal) {
        _ = (meal.dto, meal.statusRaw, meal.statusChangedAt, meal.eatenFraction, meal.order, meal.day)
    }

    private static func load(_ day: DayPlan) {
        for meal in day.meals { load(meal) }
        for extra in day.extras { _ = (extra.name, extra.quantityLabel, extra.macros, extra.loggedAt, extra.day) }
        _ = (day.dayKey, day.offset, day.plan)
    }

    private static func load(_ plan: WeeklyPlan) {
        for day in plan.days { load(day) }
        for item in plan.shoppingItems { _ = (item.line, item.isChecked) }
        _ = (plan.id, plan.createdAt, plan.startDayKey, plan.targetsData, plan.prepSessionsData, plan.pantryData, plan.isCurrent)
    }

    private func drop(_ day: DayPlan, from plan: WeeklyPlan) {
        Self.load(day)
        plan.days.removeAll { $0.persistentModelID == day.persistentModelID }
        context.delete(day)
    }

    /// Semaine supprimée ailleurs : supprimée ici, sauf journal déjà noté (elle passe alors dans l'historique). Sortie
    /// d'iCloud parce que terminée : gardée.
    private func remove(_ plan: WeeklyPlan) throws {
        guard plan.endDay >= today.adding(days: -Self.pastDays) else { return }
        if plan.days.contains(where: Self.isLogged) {
            plan.isCurrent = false
        } else {
            Self.load(plan)
            try PlanStore.deletePlan(plan, in: context)
        }
    }

    private func applyShopping(_ plan: WeeklyPlan, _ fields: CloudFields, _ changed: Set<String>) {
        for item in plan.shoppingItems where changed.contains("tick:\(item.key)") {
            item.isChecked = fields["tick:\(item.key)"] != nil
        }
        if changed.contains("paid"), let paid = Self.value(SharedReceipt.self, fields["paid"]) {
            ShoppingReceipt.record(paid.amount, planID: plan.id, at: paid.date, in: context)
        }
        guard changed.contains("validated") else { return }
        if let date = Self.value(Date.self, fields["validated"]) {
            ShoppingValidation.validate(plan, at: date, in: context)
        } else {
            ShoppingValidation.reopen(plan, in: context)
        }
    }

    /// Même recette enregistrée sur deux appareils : une seule gardée, la même partout (plus petit identifiant).
    private func applyRecipe(_ id: UUID, _ change: CloudChange) throws {
        let all = try context.fetch(FetchDescriptor<SavedRecipe>())
        let existing = all.first { $0.id == id }
        guard case .update(let fields, let changed) = change else {
            if let existing { delete(existing) }
            return
        }
        guard !changed.isEmpty, let shared = Self.value(SharedMeal.self, fields["content"]) else { return }
        let dto = Self.dto(shared, cost: Self.value(SharedCost.self, fields["cost"]))
        if existing == nil, let twin = all.first(where: { RecipeBook.key($0.name) == RecipeBook.key(dto.name) }) {
            guard id.uuidString < twin.id.uuidString else { return }
            delete(twin)
        }
        let recipe = existing ?? SavedRecipe(meal: dto, savedAt: Self.value(Date.self, fields["saved"]) ?? Date())
        if existing == nil {
            recipe.id = id
            context.insert(recipe)
        } else {
            recipe.apply(dto)
        }
        recipe.isQueued = Self.value(Bool.self, fields["queued"]) ?? recipe.isQueued
    }

    private func delete(_ recipe: SavedRecipe) {
        _ = (recipe.dto, recipe.id, recipe.savedAt, recipe.isQueued)
        context.delete(recipe)
    }

    private func applyTaste(_ fields: CloudFields, _ changed: Set<String>) throws {
        guard let preferences = try context.fetch(FetchDescriptor<Preferences>()).first else { return }
        let initial = Preferences()
        func set<T: Decodable>(_ key: String, _ path: ReferenceWritableKeyPath<Preferences, T>) {
            if changed.contains(key) { preferences[keyPath: path] = Self.value(T.self, fields[key]) ?? initial[keyPath: path] }
        }
        set("budget", \.weeklyBudget)
        set("tolerance", \.tolerance)
        set("prepMinutes", \.maxPrepMinutes)
        set("batch", \.batchCooking)
        if changed.contains("availability") {
            preferences.availability = Self.value(String.self, fields["availability"]).flatMap(IngredientAvailability.init(rawValue:))
                ?? initial.availability
        }
        for (prefix, path) in Self.tasteLists where changed.contains(where: { $0.hasPrefix(prefix) }) {
            let wanted = Set(fields.keys.filter { $0.hasPrefix(prefix) }.map { String($0.dropFirst(prefix.count)) })
            let kept = preferences[keyPath: path].filter(wanted.contains)
            preferences[keyPath: path] = kept + wanted.subtracting(kept).sorted()
        }
    }

    private func applyStock(_ fields: CloudFields) {
        let items = fields.filter { $0.key.hasPrefix("item:") }.compactMap { Self.value(ManualStockItem.self, $0.value) }
        ManualStock.save(items.sorted { ($0.addedDay, $0.id.uuidString) < ($1.addedDay, $1.id.uuidString) }, in: defaults)
        var removals: [String: Int] = [:]
        for (key, data) in fields where key.hasPrefix("removed:") {
            removals[String(key.dropFirst("removed:".count))] = Self.value(Int.self, data)
        }
        defaults.set(removals, forKey: ManualStock.removalsKey)
        // Stock déduit des courses.
        for plan in PlanStore.activePlans(in: context) { rebuildList(of: plan) }
    }

    // MARK: Valeurs

    public static func planName(_ id: UUID) -> String { "plan-\(id.uuidString)" }
    static func recipeName(_ id: UUID) -> String { "recipe-\(id.uuidString)" }

    private static func id(_ name: String, prefix: String) -> UUID? {
        name.hasPrefix(prefix) ? UUID(uuidString: String(name.dropFirst(prefix.count))) : nil
    }

    private static func dayKey(_ field: String) -> Int? { field.hasPrefix("day:") ? Int(field.dropFirst(4)) : nil }

    /// Même valeur, mêmes octets : clés triées.
    private static func json(_ value: some Encodable) -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return (try? encoder.encode(value)) ?? Data()
    }

    private static func value<T: Decodable>(_ type: T.Type, _ data: Data?) -> T? {
        data.flatMap { try? JSONDecoder().decode(type, from: $0) }
    }

    private static func unpriced(_ item: IngredientDTO) -> IngredientDTO {
        var item = item
        item.costEur = 0
        item.unitPriceEur = nil
        return item
    }

    private static func meal(_ dto: MealDTO) -> SharedMeal {
        SharedMeal(
            type: dto.type.rawValue, name: dto.name, time: dto.time, session: dto.prepSessionRef,
            ingredients: dto.ingredients.map(unpriced), steps: dto.steps, prepMinutes: dto.prepMinutes,
            kcal: dto.kcal, protein: dto.proteinG, carbs: dto.carbsG, fat: dto.fatG
        )
    }

    private static func cost(_ dto: MealDTO) -> SharedCost {
        SharedCost(meal: dto.costEur, ingredients: dto.ingredients.map(\.costEur), unitPrices: dto.ingredients.map(\.unitPriceEur))
    }

    private static func dto(_ meal: SharedMeal, cost: SharedCost?) -> MealDTO {
        var ingredients = meal.ingredients
        if let cost, cost.ingredients.count == ingredients.count, cost.unitPrices.count == ingredients.count {
            for index in ingredients.indices {
                ingredients[index].costEur = cost.ingredients[index]
                ingredients[index].unitPriceEur = cost.unitPrices[index]
            }
        }
        return MealDTO(
            type: MealType(rawValue: meal.type) ?? .lunch, name: meal.name, ingredients: ingredients, steps: meal.steps,
            prepMinutes: meal.prepMinutes, costEur: cost?.meal ?? 0, kcal: meal.kcal, proteinG: meal.protein, carbsG: meal.carbs,
            fatG: meal.fat, prepSessionRef: meal.session, time: meal.time
        )
    }
}

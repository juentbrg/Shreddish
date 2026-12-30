import Foundation
import Observation
import ShreddishCore
import SwiftData

/// Recettes rédigées après la semaine, en arrière-plan (spec 010). Un repas ouvert avant sa recette passe
/// en priorité. Échec : recette laissée vide, redemandée à l'ouverture du repas ou au prochain lancement.
/// Batch cooking (spec 025, FR-2505) : un appel par session écrit son déroulé et les étapes du jour J de ses
/// repas, à la place de leurs recettes ; session en échec : ses repas reçoivent une recette classique.
@MainActor
@Observable
final class RecipeGenerator {
    static let maxConcurrent = 4

    private let client: OpenAIClient
    private let access: any AIAccessProvider
    /// Repas en cours de rédaction.
    private(set) var inFlight: Set<PersistentIdentifier> = []
    private var queue: [PersistentIdentifier] = []
    /// Sessions en cours d'écriture, puis en échec pendant ce lancement (« planning-index »).
    private(set) var sessionsInFlight: Set<String> = []
    private var failedSessions: Set<String> = []
    /// Recettes refusées une fois pour un allergène dans les étapes : la suivante est gardée (alerte sur le
    /// repas), pour ne pas redemander sans fin.
    private var allergyRefused: Set<PersistentIdentifier> = []

    private let hasConsent: () -> Bool

    init(client: OpenAIClient, access: any AIAccessProvider, hasConsent: @escaping () -> Bool = { AIConsent.isGranted }) {
        self.client = client
        self.access = access
        self.hasConsent = hasConsent
    }

    /// Préférences envoyées avec la langue de l'appareil (étapes traduites, spec 017).
    private func languagePreferences(_ preferences: Preferences) -> PromptPreferences {
        var prompt = preferences.promptPreferences
        prompt.language = PlanGenerator.outputLanguage
        return prompt
    }

    func isPreparing(_ meal: Meal) -> Bool {
        inFlight.contains(meal.persistentModelID) || queue.contains(meal.persistentModelID)
            || Self.sessionKey(of: meal).map(sessionsInFlight.contains) == true
    }

    /// Met en file toutes les recettes manquantes des plannings actifs ; déroulés de session d'abord.
    func fillMissing(in context: ModelContext) {
        // Rien n'est envoyé à OpenAI sans consentement (spec 017).
        guard hasConsent() else { return }
        writeSessions(in: context)
        let meals = PlanStore.activePlans(in: context).flatMap(\.sortedDays).flatMap(\.sortedMeals).filter(\.needsRecipe)
        for meal in meals where !isPreparing(meal) && !awaitsSession(meal, in: context) {
            queue.append(meal.persistentModelID)
        }
        pump(context)
    }

    /// Repas ouvert : rédigé tout de suite, hors file (repas préparé : sa session).
    func prioritize(_ meal: Meal, in context: ModelContext) {
        guard hasConsent(), meal.needsRecipe, !inFlight.contains(meal.persistentModelID) else { return }
        if awaitsSession(meal, in: context) {
            writeSessions(in: context)
            return
        }
        queue.removeAll { $0 == meal.persistentModelID }
        start(meal.persistentModelID, in: context)
    }

    /// « Tout supprimer » : recettes en attente oubliées.
    func forget() {
        queue.removeAll()
        failedSessions.removeAll()
        allergyRefused.removeAll()
    }

    /// Relu dans la base : lire un repas supprimé entre-temps (jour régénéré, planning effacé) arrête l'app.
    private static func meal(_ id: PersistentIdentifier, in context: ModelContext) -> Meal? {
        let fetch = FetchDescriptor<Meal>(predicate: #Predicate { $0.persistentModelID == id })
        return (try? context.fetch(fetch))?.first { !$0.isDeleted }
    }

    private static func plan(_ id: UUID, in context: ModelContext) -> WeeklyPlan? {
        let fetch = FetchDescriptor<WeeklyPlan>(predicate: #Predicate { $0.id == id })
        return (try? context.fetch(fetch))?.first { !$0.isDeleted }
    }

    /// Attend la fin de la file (tests).
    func waitUntilIdle() async {
        while !inFlight.isEmpty || !queue.isEmpty || !sessionsInFlight.isEmpty {
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    // MARK: Batch cooking (spec 025)

    private static func sessionKey(planID: UUID, index: Int) -> String { "\(planID)-\(index)" }

    private static func sessionKey(of meal: Meal) -> String? {
        guard let ref = meal.prepSessionRef, let plan = meal.day?.plan else { return nil }
        return sessionKey(planID: plan.id, index: ref)
    }

    /// Repas préparé dont la session attend son déroulé : ses étapes viendront de là.
    private func awaitsSession(_ meal: Meal, in context: ModelContext) -> Bool {
        guard let key = Self.sessionKey(of: meal), !failedSessions.contains(key) else { return false }
        return BatchPlan.sessionsToWrite(in: context).contains {
            Self.sessionKey(planID: $0.plan.id, index: $0.content.session.index) == key
        }
    }

    /// Moment du repas dans l'étiquette d'une boîte : « samedi midi ».
    static func mealPart(_ type: MealType) -> String {
        switch type {
        case .breakfast: String(localized: "matin")
        case .lunch: String(localized: "midi")
        case .snack: String(localized: "collation")
        case .dinner: String(localized: "soir")
        }
    }

    /// Entrée de la tâche `prep_session` : repas liés aux quantités du foyer, riz cuit le jour même signalé (FR-3313).
    static func sessionInput(_ content: BatchPlan.Content, portions: Double, preferences: PromptPreferences) -> String {
        let meals = content.meals.enumerated().map { index, meal in
            var dto = meal.dto
            dto.ingredients = Household.scaled(dto.ingredients, portions: portions)
            let label = meal.day.map { "\(Format.weekdayName($0.day)) \(mealPart(meal.type))" } ?? meal.type.label
            return PromptBuilder.PrepSessionMeal(
                dayOffset: meal.day?.offset ?? content.session.dayOffset, label: label, meal: dto,
                riceSameDay: content.riceSameDay.contains(index)
            )
        }
        return PromptBuilder.prepSessionInput(
            session: content.session, meals: meals, householdPortions: portions, preferences: preferences
        )
    }

    /// Déroulés manquants ou périmés (repas liés changés) écrits, un appel par session.
    private func writeSessions(in context: ModelContext) {
        guard hasConsent(), access.isConfigured,
              let preferences = (try? context.fetch(FetchDescriptor<Preferences>()))?.first else { return }
        let portions = Household.portions(in: context)
        let prompt = languagePreferences(preferences)
        for (plan, content) in BatchPlan.sessionsToWrite(in: context) {
            let key = Self.sessionKey(planID: plan.id, index: content.session.index)
            guard !sessionsInFlight.contains(key), !failedSessions.contains(key) else { continue }
            sessionsInFlight.insert(key)
            let input = Self.sessionInput(content, portions: portions, preferences: prompt)
            let client = client
            let access = access
            let planID = plan.id
            Task {
                // Un ticket « recette » par déroulé (spec 031) ; refus du serveur : session en échec, comme une panne.
                let granted = try? await access.access(for: .recipe)
                let data = if let granted {
                    try? await client.generate(
                        kind: .prepSession, instructions: PromptBuilder.prepSessionInstructions(), input: input,
                        model: AIConfig.defaultModel, access: granted
                    )
                } else { Data?.none }
                let response = data.flatMap { try? AIResponseDecoder.decodePrepSession($0) }
                // Planning toujours là et repas inchangés pendant l'écriture : déroulé enregistré.
                if let response, let plan = Self.plan(planID, in: context),
                   let session = plan.prepSessions.first(where: { $0.index == content.session.index }) {
                    let current = BatchPlan.content(of: session, in: plan, portions: Household.portions(in: context))
                    if current.signature == content.signature {
                        BatchPlan.store(response, for: current, in: plan)
                        try? context.save()
                    }
                } else if response == nil {
                    failedSessions.insert(key)
                }
                sessionsInFlight.remove(key)
                fillMissing(in: context)
            }
        }
    }

    private func pump(_ context: ModelContext) {
        // Rien n'est envoyé à OpenAI sans consentement (spec 017).
        guard hasConsent() else { return }
        while inFlight.count < Self.maxConcurrent, !queue.isEmpty {
            start(queue.removeFirst(), in: context)
        }
    }

    private func start(_ id: PersistentIdentifier, in context: ModelContext) {
        guard hasConsent(), let meal = Self.meal(id, in: context), meal.needsRecipe,
              let request = request(for: meal, in: context) else { return }
        inFlight.insert(id)
        let client = client
        let access = access
        Task {
            // Un ticket « recette » par recette (spec 031).
            let granted = try? await access.access(for: .recipe)
            let steps = if let granted {
                try? await client.generate(
                    kind: .recipe, instructions: PromptBuilder.recipeInstructions(), input: request.input,
                    model: request.model, access: granted
                )
            } else { Data?.none }
            let parsed = steps.flatMap { try? AIResponseDecoder.decodeRecipe($0) }
            // Repas remplacé ou supprimé pendant la rédaction : recherché par identifiant, jamais lu supprimé.
            if let parsed, let meal = Self.meal(id, in: context), meal.needsRecipe {
                // Étape qui ajoute un allergène du foyer (« parsème de sésame ») : recette refusée, redemandée
                // à l'ouverture du repas ou au prochain lancement.
                var written = meal.dto
                written.steps = parsed
                // Plat déjà en conflit (allergie ajoutée depuis) : signalé sur le repas, recette gardée.
                let addsAllergen = AllergyGuard.conflict(in: written, allergies: request.allergies) != nil
                    && AllergyGuard.conflict(in: meal.dto, allergies: request.allergies) == nil
                if addsAllergen, !self.allergyRefused.contains(id) {
                    self.allergyRefused.insert(id)
                } else {
                    meal.steps = parsed
                    try? context.save()
                }
            }
            inFlight.remove(id)
            pump(context)
        }
    }

    private struct Request {
        let input: String
        let model: String
        /// Allergies du foyer au moment de la demande.
        var allergies: [String] = []
    }

    private func request(for meal: Meal, in context: ModelContext) -> Request? {
        guard access.isConfigured,
              let preferences = (try? context.fetch(FetchDescriptor<Preferences>()))?.first else { return nil }
        let supplements = preferences.ownedSupplementDetails
        var doses: [String] = []
        if let day = meal.day {
            let meals = day.sortedMeals
            if let host = SupplementPlacement.hostIndex(in: meals.map(\.dto), trainingTimeMinutes: preferences.trainingTimeMinutes),
               meals[host].persistentModelID == meal.persistentModelID {
                doses = SupplementPlacement.doses(supplements)
            }
        }
        return Request(
            input: PromptBuilder.recipeInput(meal: meal.dto, supplementDoses: doses, preferences: languagePreferences(preferences)),
            model: AIConfig.defaultModel, allergies: preferences.householdAllergies
        )
    }
}

/// Correspondances ingrédient → Ciqual gardées dans les réglages de l'app (spec 010). -1 : absent de Ciqual.
final class UserDefaultsFoodMatchCache: FoodMatchCache, @unchecked Sendable {
    static let key = "foodMatches"
    private let defaults: UserDefaults
    private let lock = NSLock()

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func code(for key: String) -> Int?? {
        lock.withLock {
            guard let value = (defaults.dictionary(forKey: Self.key) as? [String: Int])?[key] else { return nil }
            return .some(value < 0 ? nil : value)
        }
    }

    func store(_ code: Int?, for key: String) {
        lock.withLock {
            var entries = defaults.dictionary(forKey: Self.key) as? [String: Int] ?? [:]
            entries[key] = code ?? -1
            defaults.set(entries, forKey: Self.key)
        }
    }

    func removeAll() {
        defaults.removeObject(forKey: Self.key)
    }
}

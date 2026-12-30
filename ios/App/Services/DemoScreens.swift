#if DEBUG
import ShreddishCore
import SwiftData
import SwiftUI

/// Écran ouvert directement en démo (`-uitest-show eau`) : captures d'écran page par page (spec 035).
struct DemoScreens: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @State private var name: String?

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: shown("sheet")) { sheet(name ?? "") }
            .fullScreenCover(isPresented: shown("page")) { NavigationStack { page(name ?? "") } }
            .task {
                guard ProcessInfo.processInfo.arguments.contains("-uitest-demo") else { return }
                try? await Task.sleep(for: .milliseconds(900))
                fillStock()
                check()
                await showAll()
                guard let count = DemoData.argument("-uitest-eat").flatMap(Int.init), let day = today else { return }
                for meal in day.sortedMeals.prefix(count) {
                    try? await Task.sleep(for: .milliseconds(700))
                    meal.setStatus(.eaten, at: model.clock.now)
                }
                // Écart de tant de kcal (`-uitest-ecart`) : jour fini près de la cible.
                guard let kcal = DemoData.argument("-uitest-ecart").flatMap(Double.init) else { return }
                let extra = ExtraEntry(
                    name: "Biscuits", quantityLabel: nil, macros: .init(kcal: kcal, proteinG: 1, carbsG: 12, fatG: 6), loggedAt: model.clock.now
                )
                context.insert(extra)
                extra.day = day
            }
    }

    /// Étagères garnies (`-uitest-stock`), vidées sinon.
    private func fillStock() {
        guard ProcessInfo.processInfo.arguments.contains("-uitest-stock") else { return ManualStock.save([]) }
        // « ~ » : quantité estimée ; « * » : congelé.
        let foods = [
            "riz": "~500", "huile": "681", "lentille": "350", "avoine": "180", "pates": "56", "oeuf": "2", "emmental": "80",
            "brocoli": "~*400", "saumon": "~*250", "epinard": "120",
        ]
        ManualStock.save(foods.compactMap { query, amount in
            let found = PriceCatalog.shared.products.filter { TextNormalizer.basic($0.label).contains(query) }
            return (found.first { TextNormalizer.basic($0.label).hasPrefix(query) } ?? found.first).map {
                ManualStockItem(
                    productId: $0.id, quantity: Double(amount.filter(\.isNumber)) ?? 100, addedDay: model.today.julianDayNumber,
                    estimated: amount.contains("~"), frozen: amount.contains("*")
                )
            }
        })
    }

    /// Courses cochées (`-uitest-coches 5`, `99` : toutes), validées avec `-uitest-valide`.
    private func check() {
        guard let count = DemoData.argument("-uitest-coches").flatMap(Int.init), let plan = today?.plan else { return }
        let items = plan.shoppingItems.sorted { ($0.aisle.sortIndex, $0.name) < ($1.aisle.sortIndex, $1.name) }
        for item in items.prefix(count) { item.isChecked = true }
        if ProcessInfo.processInfo.arguments.contains("-uitest-valide") {
            ShoppingValidation.validate(plan, at: model.clock.now, in: context)
        }
        try? context.save()
    }

    /// Écrans l'un après l'autre (`-uitest-show a,b`) : `demo-ready` écrit une fois l'écran posé, attendu effacé pour passer au suivant.
    private func showAll() async {
        let names = DemoData.argument("-uitest-show")?.split(separator: ",").map(String.init) ?? []
        guard names.count > 1 else { return name = names.first }
        let signal = FileManager.default.temporaryDirectory.appending(path: "demo-ready")
        for (index, next) in names.enumerated() {
            let parts = next.split(separator: ":")
            name = String(parts[0])
            try? await Task.sleep(for: .seconds(parts.count > 1 ? Double(parts[1]) ?? 1.6 : 1.6))
            try? Data(next.utf8).write(to: signal)
            while FileManager.default.fileExists(atPath: signal.path) { try? await Task.sleep(for: .milliseconds(60)) }
            guard index < names.count - 1 else { return }
            name = nil
            try? await Task.sleep(for: .milliseconds(650))
        }
    }

    private func shown(_ kind: String) -> Binding<Bool> {
        Binding(get: { name?.hasPrefix(kind) == true }, set: { if !$0 { name = nil } })
    }

    private var today: DayPlan? {
        ((try? context.fetch(FetchDescriptor<DayPlan>())) ?? []).first { $0.day == model.today }
    }

    /// Semaine passée, entièrement suivie.
    private var past: WeeklyPlan? {
        ((try? context.fetch(FetchDescriptor<WeeklyPlan>())) ?? []).first { $0.endDay < model.today }
    }

    @ViewBuilder private func sheet(_ name: String) -> some View {
        if let day = today, let plan = day.plan, let meal = day.sortedMeals.dropFirst().first {
            switch name.dropFirst(6) {
            case "options":
                WeekOptionsSheet(plan: day.plan, summaryPlan: day.plan, hasPlans: true, canPlan: true, historyCount: 8) { _ in }
            case "planifier": NewWeekSheet(today: model.today, activePlans: day.plan.map { [$0] } ?? []) { _, _, _, _ in }
            case "regenerer": RegenerateDaySheet(day: day, today: model.today) { _ in }
            case "erreur":
                ConfirmSheet(
                    glyph: .food("casserole"), title: Text("Génération impossible"),
                    message: Text("Le service ne répond pas. Réessaie dans un instant."), confirm: "OK", cancel: nil
                ) {}
            case "alertes": AlertsSheet(plan: day.plan)
            case "part": PartSheet(meal: meal, logger: DayLogger(), canReplace: true) {}
            case "eau": HydrationSheet(day: day.day)
            case "ecarts": ExtrasSheet(day: day) {}
            case "ecart": QuickAddView(day: day)
            case "modifier": MealEditView(meal: meal.dto) { _ in }
            case "signaler": ReportMealSheet(meal: meal.dto) {}
            case "remplacer": ReplaceMealSheet(mealName: meal.name, type: meal.type, preferences: nil) { _ in } pick: { _ in }
            case "saisie": AddExtraView(day: day)
            case "portion": PortionView(choice: PortionChoice(food: FoodSearch.search("chocolat noir")[0])) { _, _ in }
            case "pesee": WeighInSheet()
            default: shoppingSheet(name, plan: plan)
            }
        }
    }

    @ViewBuilder private func shoppingSheet(_ name: String, plan: WeeklyPlan) -> some View {
        switch name.dropFirst(6) {
            case "partager": ShareListSheet(plan: plan) {}
            case "rappels": RemindersDeniedSheet {}
            case "ticket": ReceiptSheet(plan: plan, budget: 60)
            case "article":
                ItemActionsSheet(item: plan.shoppingItems[3], use: [:], isLocked: false, upcoming: { _ in 4 }, ban: { _ in }, revert: { _ in })
            case "bocal": StockEditSheet(row: nil, start: "riz") { _ in }
            case "pieces": StockEditSheet(row: nil, start: "oignon") { _ in }
            case "mesures": MeasurementSheet(last: [])
        case "ajoutstock": StockEditSheet(row: nil) { _ in }
        case "membre": MemberSheet(member: nil, mainKcal: 2000) { _ in }
        case "complement": SupplementSheet(name: "Whey", preferences: Preferences())
        case "dose": SupplementSheet(name: "Créatine", preferences: Preferences())
        case "allergie": AddItemSheet(title: "Autre allergie", placeholder: "ex. kiwi", suggestions: Suggestions.foods) { _ in }
        case "accord": AIConsentView()
        case "icloud": CloudAllergySheet(allergies: ["Lait", "Kiwi"]) {}
        case "carte": WeekShareSheet(plan: plan, summary: PlanStore.fullShoppingSummary(for: plan, in: context), budget: 60, goal: .cut)
        case "offre": PaywallView()
        default: Text(verbatim: name)
        }
    }

    @ViewBuilder private func page(_ name: String) -> some View {
        if let day = today, let meal = day.sortedMeals.dropFirst().first, let plan = day.plan {
            switch name.dropFirst(5) {
            case "fiche": MealDetailView(meal: meal)
            case "cuisine": CookingModeView(steps: meal.steps, foods: meal.ingredients, title: meal.name, start: 1) { _ in }
            case "recette": SavedRecipeView(recipe: ((try? context.fetch(FetchDescriptor<SavedRecipe>())) ?? [])[0])
            case "batch": PrepSessionView(plan: plan)
            case "bilan": WeeklySummaryView(plan: past ?? plan)
            case "occupe": BusyOverlay(message: String(localized: "Recherche d'une alternative…"))
            case "generation": WeekGenerationPreview()
            case "historique": PlanHistoryView()
            case "stock": StockView(plan: plan)
            case "profil": SettingsView()
            default: trackingPage(name)
            }
        }
    }

    @ViewBuilder private func trackingPage(_ name: String) -> some View {
        switch name.dropFirst(5) {
        case "pesees": WeightView()
        case "cible": TargetDetailView()
        case "macros": MacroSettingsView()
        case "calibration": CalibrationView()
        case "progres": BodyProgressView()
        default: settingsPage(name)
        }
    }

    @ViewBuilder private func settingsPage(_ name: String) -> some View {
        switch name.dropFirst(5) {
        case "modifier": ProfileEditView()
        case "foyer": HouseholdView()
        case "journalmembre":
            if let member = ((try? context.fetch(FetchDescriptor<HouseholdMember>())) ?? []).first { MemberJournalView(member: member) }
        case "hydratation": HydrationSettingsView()
        case "rappels": NotificationSettingsView()
        case "sante": HealthSettingsView()
        case "icloud": CloudSettingsView()
        case "abonnement": SubscriptionSettingsView()
        case "confidentialite": PrivacySettingsView()
        case "legal": LegalText(title: "Politique de confidentialité", text: LegalTexts.privacy)
        case "code": InviteCodeView()
        case "cartes": shareCards
        case "erreurbase": StoreErrorView {}
        default: preferencesPage(name)
        }
    }

    @ViewBuilder private func preferencesPage(_ name: String) -> some View {
        if let preferences = ((try? context.fetch(FetchDescriptor<Preferences>())) ?? []).first {
            switch name.dropFirst(5) {
            case "preferences": PreferencesView()
            case "rythme": RhythmPage(preferences: preferences)
            case "gouts": TastesPage(preferences: preferences)
            case "alimentation": HealthPreferencesPage(preferences: preferences)
            case "budget": BudgetPreferencesPage()
            case "equipement": KitchenPage(preferences: preferences)
            default: Text(verbatim: name)
            }
        }
    }

    /// Les sept cartes de partage, réduites.
    @ViewBuilder private var shareCards: some View {
        if let plan = today?.plan {
            let weights = ((try? context.fetch(FetchDescriptor<WeightEntry>())) ?? []).map { WeightPoint(day: $0.day, weightKg: $0.weightKg) }
            let report = MonthlyReport.make(today: model.today, weights: weights, measurements: [], meals: [])
            let shot = UIImage(named: "Food/tomate").map { ShareShot(image: $0, day: model.today) }
            let summary = PlanStore.fullShoppingSummary(for: plan, in: context)
            let cards: [AnyView] = WeekShareCard.Style.allCases.map {
                AnyView(WeekShareCard(plan: plan, summary: summary, budget: 60, goal: .cut, style: $0))
            } + [
                AnyView(ProgressShareCard(report: report, goal: .cut, today: model.today)),
                AnyView(ProgressShareCard(report: report, goal: .bulk, today: model.today, showNumbers: true)),
                AnyView(ProgressShareCard(report: report, goal: .recomp, today: model.today, before: shot, after: shot)),
                AnyView(ReceiptShareCard(
                    comparison: ReceiptComparison(estimatedEUR: 53.06, paidEUR: 51.4, budgetEUR: 60), meals: 28, portions: 1,
                    dates: Format.shortRange(plan)
                )),
            ]
            LazyVGrid(columns: [GridItem(), GridItem(), GridItem()], spacing: 6) {
                ForEach(0..<cards.count, id: \.self) { index in
                    cards[index].environment(\.colorScheme, .light).scaleEffect(0.35).frame(width: 126, height: 224)
                }
            }
        }
    }
}
#endif

import ShreddishCore
import SwiftData
import SwiftUI

/// Liste de courses agrégée par rayon depuis le planning courant (US5, FR-015), en étals de marché (spec 035) : ticket estimé
/// en tête, un étal par rayon, articles qui sautent dans le panier posé en bas.
struct ShoppingListView: View {
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<WeeklyPlan> { $0.isCurrent }, sort: \WeeklyPlan.createdAt, order: .reverse)
    var plans: [WeeklyPlan]
    @Query var allPreferences: [Preferences]
    /// Foyer : budget saisi par portion × portions (2026-12-15).
    @Query var members: [HouseholdMember]
    /// Courses validées (spec 019) : observées pour rafraîchir l'écran à la validation.
    @Query var validations: [ShoppingValidation]
    @Query var profiles: [Profile]
    @Environment(AppModel.self) private var model
    @State private var selectedPlanID: UUID?
    @State private var sheet: ShoppingSheet?
    /// Liste du planning suivant recalculée après les coches, une fois l'animation passée (coches en rafale).
    @State private var followingRebuild: Task<Void, Never>?
    /// Réponses aux achats malins du planning (spec 027, FR-2718) : relues après chaque choix.
    @State private var hackRevision = 0
    @State private var flight = BasketFlight()
    /// Produits en stock déduits de la liste, par planning ; absent : pas encore comptés.
    @State private var stockCounts: [UUID: Int] = [:]
    /// Première ouverture : premier rayon seul, les autres juste après, l'onglet répond sans attendre toute la liste.
    @State private var isSettled = false

    private var activePlans: [WeeklyPlan] { plans.sorted { $0.startDay < $1.startDay } }

    /// Par défaut la semaine la plus lointaine : on fait les courses pour la semaine à venir (spec 006).
    private var shownPlan: WeeklyPlan? { activePlans.first { $0.id == selectedPlanID } ?? activePlans.last }

    var body: some View {
        let plan = shownPlan.flatMap { $0.shoppingItems.isEmpty ? nil : $0 }
        NavigationStack {
            RootPage(
                tab: .shopping, palette: Theme.action, columns: plan != nil, spacing: 16, isStall: true,
                accessory: plan.map { AnyView(basket($0)) }
            ) {
                RootTitle(title: Text("Courses"), subtitle: plan.map(subtitle)) {
                    if let plan, !ShoppingExport.toBuy(plan).isEmpty {
                        RoundButton("Partager la liste", icon: "share") { sheet = .share(plan) }
                            .accessibilityIdentifier("shareShoppingList")
                    }
                }
            } content: {
                if let plan { list(plan) } else { empty }
            }
            .overlay { FlyingFoods(flight: flight) }
            .sheet(item: $sheet, content: sheetContent)
        }
    }

    private func subtitle(_ plan: WeeklyPlan) -> String {
        // Nombre et « articles » insécables : jamais « 7 / articles » sur deux lignes.
        let count = plan.shoppingItems.count
        return "\(Format.shortRange(plan)) · " + (count == 1 ? String(localized: "1 article") : String(localized: "\(count)\u{00A0}articles"))
    }

    @ViewBuilder private func weekPicker(_ plan: WeeklyPlan) -> some View {
        if activePlans.count > 1 {
            WeekNavigator(weeks: activePlans, selected: plan, today: model.today, palette: Theme.neutral) { id in
                withAnimation(Motion.snappy) { selectedPlanID = id }
            }
            .marketCard(padding: 4, radius: 30)
        }
    }

    private var empty: some View {
        VStack(spacing: 0) {
            // Semaine sans rien à acheter : l'autre reste accessible.
            if let shownPlan { weekPicker(shownPlan) }
            // Radis endormi dans le panier.
            RadishView(height: 210, mood: .asleep).rotationEffect(.degrees(18)).offset(x: 8, y: -62)
                .frame(width: 180, height: 180)
                .overlay { FoodImage("panier", size: 180).offset(y: 34) }
                .modifier(Bob()).padding(.top, 70).padding(.bottom, 20)
            Text("Liste vide").font(Theme.display(32, .heavy, relativeTo: .title)).tracking(-0.8).foregroundStyle(Theme.ink)
                .padding(.top, 24)
                .accessibilityAddTraits(.isHeader)
            Text("La liste se remplit à partir de ton planning de la semaine.")
                .font(Theme.text(.body)).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
                .padding(.top, 8).padding(.bottom, 26).padding(.horizontal, 24)
            // Stock tenu à la main (FR-2725), même sans liste : ajouter ce qu'on a déjà avant de planifier.
            StockButton(plan: shownPlan, count: 0)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: Liste

    @ViewBuilder private func list(_ plan: WeeklyPlan) -> some View {
        let items = plan.shoppingItems
        let grouped = Dictionary(grouping: items, by: \.aisle)
        let aisles = grouped.keys.sorted { $0.sortIndex < $1.sortIndex }
        let isValidated = validation(of: plan) != nil
        let logged = plan.days.flatMap(\.meals).filter { $0.status != .planned }.count
        let uses = hackRevision >= 0 ? PlanHacks.uses(planId: plan.id) : [:]
        // Grande fenêtre : budget, stock et ticket à gauche, rayons à droite.
        SideColumns(spacing: 16) {
            weekPicker(plan)
            // Coût de la semaine face au budget : tous les repas, mangés compris (spec 019).
            costs(plan, isValidated: isValidated)
            if logged > 0, !isValidated { loggedNote(logged) }
            if !isValidated {
                // Une proposition à la fois ; la suivante après la réponse.
                ForEach(smartOffers(items, uses: uses).prefix(1), id: \.original.id) { offer in
                    SmartBuyOffer(smartBuy: offer) { decide(offer, accepted: $0, in: plan) }
                        .transition(.asymmetric(insertion: .opacity, removal: .scale(scale: 0.9).combined(with: .opacity)))
                }
            }
            TilePair {
                StockButton(plan: plan, count: stockCounts[plan.id] ?? countStock(plan), isTile: true)
                ReceiptButton(plan: plan, budget: budget(of: plan)) { sheet = .receipt(plan) }.id(plan.id)
            }
            ForEach(isSettled ? aisles : Array(aisles.prefix(1)), id: \.self) { aisle in
                AisleStall(
                    aisle: aisle, items: grouped[aisle] ?? [], hacks: uses, isLocked: isValidated, portions: Household.portions(members)
                ) { item, frame in
                    toggle(item, in: plan, from: frame)
                } showActions: { item in
                    sheet = .item(item, plan)
                }
                .equatable()
                .sideColumn(.trailing)
            }
            if !isValidated, items.contains(where: \.isChecked) {
                Button("Tout décocher") { uncheckAll(plan) }
                    .font(Theme.text(.subheadline, .semibold))
                    .foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
                    .buttonStyle(PressableStyle())
                    .sideColumn(.trailing)
            }
        }
        // Repas cochés ou décochés ailleurs (journal, montre), stock corrigé : liste et compte refaits à chaque affichage (spec 019),
        // une fois la page posée.
        .settles($isSettled)
        .task(id: "\(plan.id)-\(logged)-\(hackRevision)") {
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            PlanStore.rebuildStaleShoppingList(for: plan, in: context)
            if context.hasChanges { try? context.save() }
            stockCounts[plan.id] = countStock(plan)
        }
    }

    /// Stock montré : repas mangés retirés (FR-2728).
    private func countStock(_ plan: WeeklyPlan) -> Int {
        PlanStore.shownStock(PlanStore.stockEntries(for: plan, in: context), for: plan, in: context).count
    }

    private func costs(_ plan: WeeklyPlan, isValidated: Bool) -> some View {
        let summary = PlanStore.fullShoppingSummary(for: plan, in: context), portions = Household.portions(members)
        let isOver = !isValidated && plan.endDay >= model.today && allPreferences.first.map {
            BudgetStatus(
                cost: summary.checkoutEur, preferences: $0, days: plan.days.count, portions: portions, stock: summary.keptEur
            ).overCeiling
        } == true
        return ShoppingBudgetCard(
            summary: summary, preferences: allPreferences.first, days: plan.days.count, portions: portions, isStamped: isValidated,
            reduce: isOver ? {
                CostReduction.run(plan, profile: profiles.first, preferences: allPreferences.first, model: model, context: context)
            } : nil
        )
    }

    private func loggedNote(_ count: Int) -> some View {
        HStack(spacing: 10) {
            Ico("check", size: 20).foregroundStyle(Theme.success)
            Text(count == 1
                ? String(localized: "1 repas déjà mangé ou sauté retiré de la liste.")
                : String(localized: "\(count) repas déjà mangés ou sautés retirés de la liste."))
                .font(Theme.text(.subheadline)).foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 6)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("loggedMealsRemoved")
    }

    /// Panier : avancement et reste à payer ; tout coché, valider les courses, liste figée ensuite (spec 019).
    private func basket(_ plan: WeeklyPlan) -> some View {
        // Lignes à acheter : « Déjà chez toi » (quantité 0) n'a pas à être coché pour valider.
        let toBuy = plan.shoppingItems.filter { $0.totalQuantity > 0 }
        return BasketBar(
            progress: ShoppingProgress(
                remaining: plan.remainingShoppingEur, checked: toBuy.filter(\.isChecked).count, total: toBuy.count
            ),
            validatedOn: validation(of: plan).map {
                Format.weekdayLong(LocalDay(date: $0.validatedAt, calendar: model.clock.calendar))
            },
            flight: flight
        ) {
            withAnimation(Motion.snappy) { ShoppingValidation.validate(plan, at: model.clock.now, in: context) }
        } reopen: { sheet = .reopen(plan) }
    }

    private func validation(of plan: WeeklyPlan) -> ShoppingValidation? { validations.first { $0.planID == plan.id } }

    private func budget(of plan: WeeklyPlan) -> Double {
        allPreferences.first?.budget(days: plan.days.count, portions: Household.portions(members)) ?? 0
    }

    // MARK: Feuilles

    @ViewBuilder private func sheetContent(_ sheet: ShoppingSheet) -> some View {
        switch sheet {
        case .share(let plan): ShareListSheet(plan: plan) { self.sheet = .remindersDenied(plan) }
        case .remindersDenied(let plan): RemindersDeniedSheet { self.sheet = .share(plan) }
        case .item(let item, let plan):
            ItemActionsSheet(
                item: item, use: PlanHacks.uses(planId: plan.id), isLocked: validation(of: plan) != nil,
                upcoming: { PlanStore.upcomingMeals(containing: $0, from: model.today, in: context).count },
                ban: ban, revert: { decide($0, accepted: false, in: plan) }
            )
        case .banned(let food, let meals): bannedSheet(food, meals: meals)
        case .receipt(let plan): ReceiptSheet(plan: plan, budget: budget(of: plan))
        // Rouvrir : la liste suit de nouveau les repas restants, lignes cochées gardées (FR-2727).
        case .reopen(let plan):
            ConfirmSheet(
                glyph: .food("panier"), palette: Theme.budget, title: Text("Rouvrir la liste ?"),
                message: Text("Elle suivra de nouveau les repas restants. Tes coches sont gardées."), confirm: "Rouvrir",
                confirmID: "confirmReopen"
            ) {
                withAnimation(Motion.snappy) { ShoppingValidation.reopen(plan, in: context) }
            }
        }
    }

    private func bannedSheet(_ food: String, meals: [Meal]) -> some View {
        let note = meals.isEmpty ? Text(verbatim: "") : Text(verbatim: "\n") + Text("\(meals.count) repas à venir en contiennent.")
        return ConfirmSheet(
            glyph: .food(FoodArt.art(for: food)), title: Text("« \(food) » banni"),
            message: Text("Plus jamais proposé dans tes plannings. Tu le retrouves dans Préférences repas.") + note,
            confirm: meals.isEmpty ? "OK" : "\(MealReplacement.label(count: meals.count))", cancel: meals.isEmpty ? nil : "Plus tard"
        ) {
            guard !meals.isEmpty, !model.isBusy else { return }
            MealReplacement.runAll(meals: meals, profile: profiles.first, preferences: allPreferences.first, model: model, context: context)
        }
    }

    // MARK: Actions

    /// Coche ; article à acheter lancé vers le panier depuis son dessin.
    private func toggle(_ item: ShoppingItem, in plan: WeeklyPlan, from frame: CGRect) {
        // Courses validées : liste figée, coches comprises (spec 019).
        guard validation(of: plan) == nil else { return }
        item.isChecked.toggle()
        try? context.save()
        if item.isChecked { flight.launch(FoodArt.art(for: item.name), from: frame) }
        scheduleFollowingRebuild(after: plan)
    }

    private func uncheckAll(_ plan: WeeklyPlan) {
        for item in plan.shoppingItems { item.isChecked = false }
        // Achats figés décochés : de nouveau calculés d'après les repas restants (FR-2727).
        PlanStore.rebuildShoppingList(for: plan, in: context)
        try? context.save()
        scheduleFollowingRebuild(after: plan)
    }

    /// Restes déjà achetés reportés sur le planning suivant (spec 017, FR-1706) : recalcul différé de 0,6 s,
    /// une seule fois pour une série de coches, sans bloquer l'animation de la coche. Ligne décochée : achat figé
    /// recalculé avec les autres lignes non cochées (FR-2727).
    private func scheduleFollowingRebuild(after plan: WeeklyPlan) {
        followingRebuild?.cancel()
        followingRebuild = Task {
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            PlanStore.rebuildStaleShoppingList(for: plan, in: context)
            PlanStore.rebuildFollowingShoppingList(after: plan, in: context)
            try? context.save()
        }
    }

    /// Achats malins à proposer : produits de la liste avec un équivalent moins cher, sans réponse pour ce planning.
    private func smartOffers(_ items: [ShoppingItem], uses: [String: PlanHacks.Use]) -> [SmartBuy] {
        var seen: Set<String> = []
        return items.filter { $0.totalQuantity > 0 }.compactMap { item in
            guard let id = item.key.split(separator: "|").first.map(String.init), uses[id] == nil,
                  seen.insert(id).inserted else { return nil }
            return PriceCatalog.shared.smartBuy(productId: id)
        }
    }

    /// Réponse pour ce planning (FR-2718), gardée aussi pour l'appareil (appliquée d'office sous le minimum) ;
    /// liste recalculée (coches gardées).
    private func decide(_ smartBuy: SmartBuy, accepted: Bool, in plan: WeeklyPlan) {
        PlanHacks.set(accepted ? .accepted : .declined, for: smartBuy.original.id, planId: plan.id)
        SmartBuyChoices.set(accepted, for: smartBuy.original.id)
        withAnimation(Motion.snappy) {
            hackRevision += 1
            PlanStore.rebuildShoppingList(for: plan, in: context)
            try? context.save()
        }
    }

    private func ban(_ food: String) {
        guard let preferences = allPreferences.first else { return }
        preferences.ban(food)
        try? context.save()
        sheet = .banned(food, PlanStore.upcomingMeals(containing: food, from: model.today, in: context))
    }
}

/// Feuilles des courses : une à la fois.
enum ShoppingSheet: Identifiable {
    case share(WeeklyPlan), remindersDenied(WeeklyPlan), item(ShoppingItem, WeeklyPlan), banned(String, [Meal])
    case receipt(WeeklyPlan), reopen(WeeklyPlan)

    var id: String {
        switch self {
        case .share: "share"
        case .remindersDenied: "denied"
        case .item(let item, _): "item-\(item.key)"
        case .banned(let food, _): "banned-\(food)"
        case .receipt: "receipt"
        case .reopen: "reopen"
        }
    }
}

/// Petite carte des courses : dessin, titre, détail.
struct ShoppingTile: View {
    let art: String
    let title: Text
    let detail: String
    var detailColor = Theme.muted

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .top) {
                FoodImage(art, size: 40)
                Spacer(minLength: 0)
                RowChevron()
            }
            .padding(.bottom, 4)
            title.font(Theme.text(.body, .semibold)).foregroundStyle(Theme.ink)
            Text(verbatim: detail).font(Theme.text(.footnote)).foregroundStyle(detailColor)
        }
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background { RoundedRectangle(cornerRadius: 26, style: .continuous).fill(Theme.card).marketShadow() }
        .contentShape(Rectangle())
    }
}

/// Accès au stock (FR-2722, FR-2725) : ce qu'on a déjà, déduit de la liste.
private struct StockButton: View {
    let plan: WeeklyPlan?
    let count: Int
    var isTile = false

    var body: some View {
        NavigationLink {
            StockView(plan: plan)
        } label: {
            if isTile {
                ShoppingTile(art: "bocal", title: Text("Ton stock"), detail: detail)
            } else {
                MarketRow(title: Text("Ton stock"), detail: detail) {
                    FoodImage("bocal", size: 46)
                } trailing: { RowChevron() }
                    .marketCard(padding: 10, radius: 26)
            }
        }
        .buttonStyle(PressableStyle())
        .accessibilityIdentifier("manageStock")
    }

    private var detail: String {
        switch count {
        case 0: String(localized: "Ajoute ce que tu as déjà : il sort de la liste.")
        case 1: String(localized: "1 produit déduit de la liste")
        default: String(localized: "\(count) produits déduits de la liste")
        }
    }
}

/// Textes des achats malins (spec 027).
enum SmartBuyText {
    /// « Dégraisse, détaille en portions. Congèle ce qui ne sert pas dans les 2 jours. » (conservation du produit frais)
    static func prep(_ smartBuy: SmartBuy) -> String {
        let steps = smartBuy.prep.compactMap { key -> String? in
            switch key {
            case "degraisser": String(localized: "dégraisse")
            case "detailler": String(localized: "détaille en portions")
            case "desosser": String(localized: "désosse")
            case "decouper": String(localized: "découpe-le en morceaux (blancs, cuisses, ailes)")
            default: nil
            }
        }
        var text = steps.joined(separator: ", ")
        if let first = text.first { text = first.uppercased() + text.dropFirst() + "." }
        if smartBuy.freeze {
            text += (text.isEmpty ? "" : " ") + (smartBuy.freshDays <= 1
                ? String(localized: "Congèle ce qui ne sert pas d'ici le lendemain.")
                : String(localized: "Congèle ce qui ne sert pas dans les \(smartBuy.freshDays) jours."))
        }
        return text
    }
}

/// Proposition d'achat malin : équivalent et prix au kg paré ; dépliée, préparation et réponse, gardée.
private struct SmartBuyOffer: View {
    let smartBuy: SmartBuy
    let decide: (Bool) -> Void
    @State private var isOpen = false

    var body: some View {
        let level = Prices.shared.level
        let price = Format.money(level.local(smartBuy.perKg)), before = Format.money(level.local(smartBuy.originalPerKg))
        VStack(alignment: .leading, spacing: 12) {
            Button { withAnimation(Motion.snappy) { isOpen.toggle() } } label: {
                MarketRow(
                    title: Text("Prends plutôt : \(FoodNames.label(smartBuy.product.label))"),
                    detail: String(localized: "\(price) le kg au lieu de \(before)"), detailColor: Theme.budget.ink, minHeight: 48
                ) {
                    FoodImage(FoodArt.art(for: smartBuy.product.label), size: 44)
                } trailing: {
                    Ico("down", size: 18).foregroundStyle(Theme.budget.ink).rotationEffect(.degrees(isOpen ? 180 : 0))
                }
            }
            .buttonStyle(PressableStyle())
            .accessibilityHint(isOpen ? "Replie le détail" : "Déroule le détail")
            .accessibilityIdentifier("openSmartBuy")
            if isOpen { answer(price: price, before: before).transition(.opacity) }
        }
        .softCard(Theme.budget, padding: 12)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("smartBuyOffer")
    }

    private func answer(price: String, before: String) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Environ \(price) le kg une fois préparé, au lieu de \(before). \(SmartBuyText.prep(smartBuy))")
                .font(Theme.text(.subheadline))
                .foregroundStyle(Theme.budget.ink)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button("Oui, je prends") { decide(true) }
                    .buttonStyle(.market(.tinted(Theme.budget), small: true))
                    .accessibilityIdentifier("acceptSmartBuy")
                Button("Non merci") { decide(false) }
                    .buttonStyle(.market(.card, small: true, hugging: true))
                    .accessibilityIdentifier("declineSmartBuy")
            }
        }
        .padding(.horizontal, 4)
        .padding(.bottom, 4)
    }
}

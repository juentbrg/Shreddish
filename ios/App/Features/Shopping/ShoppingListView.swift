import ShreddishCore
import SwiftData
import SwiftUI

/// Liste de courses agrégée par rayon depuis le planning courant (US5, FR-015 ; design « Marché »).
struct ShoppingListView: View {
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<WeeklyPlan> { $0.isCurrent }, sort: \WeeklyPlan.createdAt, order: .reverse)
    var plans: [WeeklyPlan]
    @Query var allPreferences: [Preferences]
    /// Foyer : budget saisi par portion × portions (2026-12-15).
    @Query var members: [HouseholdMember]
    /// Courses validées (spec 019) : observées pour rafraîchir l'écran à la validation.
    @Query var validations: [ShoppingValidation]
    @State private var selectedPlanID: UUID?
    /// Aliment tout juste banni et nombre de repas à venir qui en contiennent.
    @State private var banned: (food: String, meals: [Meal])?
    @Query var profiles: [Profile]
    /// Résultat de l'envoi vers Rappels.
    @State private var remindersMessage: String?
    @Environment(AppModel.self) private var model
    @State private var showHelp = false
    /// Liste du planning suivant recalculée après les coches, une fois l'animation passée (coches en rafale).
    @State private var followingRebuild: Task<Void, Never>?
    /// Réponses aux achats malins du planning (spec 027, FR-2718) : relues après chaque choix.
    @State private var hackRevision = 0

    private var activePlans: [WeeklyPlan] { plans.sorted { $0.startDay < $1.startDay } }

    /// Par défaut la semaine la plus lointaine : on fait les courses pour la semaine à venir (spec 006).
    private var shownPlan: WeeklyPlan? { activePlans.first { $0.id == selectedPlanID } ?? activePlans.last }

    var body: some View {
        NavigationStack {
            Group {
                if let plan = shownPlan, !plan.shoppingItems.isEmpty {
                    list(plan)
                } else {
                    ContentUnavailableView {
                        EmptyLabel(title: "Liste vide", systemImage: "cart")
                    } description: {
                        Text("La liste se remplit à partir de ton planning de la semaine.")
                    } actions: {
                        // Stock tenu à la main (FR-2725), même sans liste : ajouter ce qu'on a déjà avant de planifier.
                        StockButton(plan: shownPlan, count: 0)
                    }
                    .paperBackground()
                }
            }
            .navigationTitle("Courses")
            .toolbar {
                if let plan = shownPlan, !ShoppingExport.toBuy(plan).isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            ShareLink(item: ShoppingExport.text(plan)) {
                                Label("Partager en texte", systemImage: "text.bubble")
                            }
                            Button("Envoyer vers Rappels", systemImage: "checklist") { sendToReminders(plan) }
                        } label: {
                            Label("Partager la liste", systemImage: "square.and.arrow.up")
                        }
                        .accessibilityIdentifier("shareShoppingList")
                    }
                }
            }
            .alert(
                remindersMessage ?? "",
                isPresented: Binding(get: { remindersMessage != nil }, set: { if !$0 { remindersMessage = nil } })
            ) {
                Button("OK", role: .cancel) {}
            }
            .alert(
                String(localized: "« \(banned?.food ?? "") » banni"),
                isPresented: Binding(get: { banned != nil }, set: { if !$0 { banned = nil } })
            ) {
                if let meals = banned?.meals, !meals.isEmpty {
                    Button(MealReplacement.label(count: meals.count)) {
                        MealReplacement.runAll(
                            meals: meals, profile: profiles.first, preferences: allPreferences.first, model: model, context: context
                        )
                    }
                    Button("Plus tard", role: .cancel) {}
                } else {
                    Button("OK", role: .cancel) {}
                }
            } message: {
                if let banned, !banned.meals.isEmpty {
                    Text("Plus jamais proposé dans tes plannings. \(banned.meals.count) repas à venir en contiennent.")
                } else {
                    Text("Plus jamais proposé dans tes plannings.")
                }
            }
        }
    }

    private func sendToReminders(_ plan: WeeklyPlan) {
        let lines = ShoppingExport.toBuy(plan).flatMap(\.items).map(ShoppingExport.line)
        Task {
            do {
                let added = try await ShoppingExport.sendToReminders(lines)
                remindersMessage = added == 0
                    ? String(localized: "Liste déjà à jour dans Rappels.")
                    : String(localized: "\(added) articles ajoutés à « Courses Shreddish » dans Rappels.")
            } catch ShoppingExport.RemindersError.denied {
                remindersMessage = String(localized: "Accès à Rappels refusé. Autorise-le dans Réglages → Shreddish.")
            } catch {
                remindersMessage = String(localized: "Envoi vers Rappels impossible.")
            }
        }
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
        withAnimation(.snappy) {
            hackRevision += 1
            PlanStore.rebuildShoppingList(for: plan, in: context)
            try? context.save()
        }
    }

    private func ban(_ food: String) {
        guard let preferences = allPreferences.first else { return }
        preferences.ban(food)
        try? context.save()
        banned = (food, PlanStore.upcomingMeals(containing: food, from: model.today, in: context))
    }

    private func list(_ plan: WeeklyPlan) -> some View {
        let items = plan.shoppingItems
        let grouped = Dictionary(grouping: items, by: \.aisle)
        let aisles = grouped.keys.sorted { $0.sortIndex < $1.sortIndex }
        let checked = items.filter(\.isChecked).count
        // Lignes à acheter : « Déjà chez toi » (quantité 0) n'a pas à être coché pour valider.
        let toBuy = items.filter { $0.totalQuantity > 0 }
        let boughtCount = toBuy.filter(\.isChecked).count
        // Coût de la semaine face au budget : tous les repas, mangés compris (spec 019).
        let summary = PlanStore.fullShoppingSummary(for: plan, in: context)
        let validation = validations.first { $0.planID == plan.id }
        let logged = plan.days.flatMap(\.meals).filter { $0.status != .planned }.count
        let uses = hackRevision >= 0 ? PlanHacks.uses(planId: plan.id) : [:]
        return ScrollView {
            // Grande fenêtre : budget, stock et ticket à gauche, rayons à droite.
            SideColumns(spacing: 16) {
                if activePlans.count > 1 {
                    WeekNavigator(weeks: activePlans, selected: plan, today: model.today, palette: Theme.action) { selectedPlanID = $0 }
                }
                subtitle(plan, count: items.count)
                ShoppingBudgetCard(
                    summary: summary, preferences: allPreferences.first, days: plan.days.count,
                    portions: Household.portions(members),
                    progress: validation == nil
                        ? ShoppingProgress(remaining: plan.remainingShoppingEur, checked: boughtCount, total: toBuy.count) : nil
                )
                ShoppingStatus(plan: plan, validation: validation, logged: logged)
                if validation == nil {
                    ForEach(smartOffers(items, uses: uses), id: \.original.id) { offer in
                        SmartBuyOffer(smartBuy: offer) { decide(offer, accepted: $0, in: plan) }
                            .transition(.asymmetric(insertion: .opacity, removal: .scale(scale: 0.9).combined(with: .opacity)))
                    }
                }
                ForEach(aisles, id: \.self) { aisle in
                    AisleCard(aisle: aisle, items: grouped[aisle] ?? [], hacks: uses, toggle: { item in
                        // Courses validées : liste figée, coches comprises (spec 019).
                        guard validation == nil else { return }
                        item.isChecked.toggle()
                        try? context.save()
                        scheduleFollowingRebuild(after: plan)
                    }, ban: ban, revert: { decide($0, accepted: false, in: plan) })
                        .sideColumn(.trailing)
                }
                // Tout coché : valider les courses, liste figée ensuite (spec 019).
                if validation == nil, !items.isEmpty, boughtCount == toBuy.count {
                    Button("Valider les courses", systemImage: "checkmark") {
                        ShoppingValidation.validate(plan, at: model.clock.now, in: context)
                    }
                    .buttonStyle(PillButtonStyle())
                    .accessibilityIdentifier("validateShopping")
                    .sideColumn(.trailing)
                }
                if checked > 0, validation == nil {
                    Button("Tout décocher") {
                        for item in items { item.isChecked = false }
                        // Achats figés décochés : de nouveau calculés d'après les repas restants (FR-2727).
                        PlanStore.rebuildShoppingList(for: plan, in: context)
                        try? context.save()
                        scheduleFollowingRebuild(after: plan)
                    }
                    .buttonStyle(PillButtonStyle(prominent: false))
                    .sideColumn(.trailing)
                }
                ReceiptSection(plan: plan, budget: allPreferences.first?.budget(days: plan.days.count, portions: Household.portions(members)) ?? 0)
                    .id(plan.id)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        // Repas cochés ou décochés ailleurs (journal, montre) : liste recalculée à l'affichage (spec 019).
        .task(id: "\(plan.id)-\(logged)") {
            PlanStore.rebuildStaleShoppingList(for: plan, in: context)
            try? context.save()
        }
        .paperBackground(columns: true)
    }

    /// Dates, nombre d'articles, aide derrière « i ».
    private func subtitle(_ plan: WeeklyPlan, count: Int) -> some View {
        HStack(spacing: 6) {
            // Nombre et « articles » insécables : jamais « 7 / articles » sur deux lignes.
            Text("\(Format.shortRange(plan)) · \(count)\u{00A0}articles · prix moyens")
                .font(Theme.text(.subheadline))
                .foregroundStyle(Theme.muted)
            Button {
                showHelp = true
            } label: {
                Image(systemName: "info.circle")
                    .font(Theme.text(.subheadline))
                    .foregroundStyle(Theme.muted)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Comment sont calculés les prix")
            .popover(isPresented: $showHelp) {
                Text("Prix moyens en France, paquets entiers. Coche ce que tu as déjà. Appui long sur un article pour le bannir.")
                    .font(Theme.text(.subheadline))
                    .foregroundStyle(Theme.ink)
                    .padding()
                    .frame(idealWidth: 300)
                    .fixedSize(horizontal: false, vertical: true)
                    .presentationCompactAdaptation(.popover)
            }
        }
    }
}

/// Courses validées (rouvrables), repas déjà mangés retirés, restes de la semaine d'avant déduits.
private struct ShoppingStatus: View {
    let plan: WeeklyPlan
    let validation: ShoppingValidation?
    let logged: Int
    @Environment(\.modelContext) private var context
    @Environment(AppModel.self) private var model
    @State private var confirmReopen = false

    var body: some View {
        if let validation {
            let day = Format.weekdayLong(LocalDay(date: validation.validatedAt, calendar: model.clock.calendar))
            HStack {
                Label(
                    String(localized: "Courses validées le \(day)"),
                    systemImage: "checkmark.seal.fill"
                )
                .font(Theme.text(.subheadline, .semibold))
                .foregroundStyle(Theme.success)
                Spacer()
                Button("Rouvrir") { confirmReopen = true }
                    .buttonStyle(CompactButtonStyle(prominent: false))
                    .accessibilityIdentifier("reopenShopping")
            }
            // Rouvrir : la liste suit de nouveau les repas restants, lignes cochées gardées (FR-2727).
            .confirmationDialog("Rouvrir la liste ?", isPresented: $confirmReopen, titleVisibility: .visible) {
                Button("Rouvrir") { ShoppingValidation.reopen(plan, in: context) }
                Button("Annuler", role: .cancel) {}
            } message: {
                Text("Elle suivra de nouveau les repas restants. Tes coches sont gardées.")
            }
        } else if logged > 0 {
            Label(
                logged == 1
                    ? String(localized: "1 repas déjà mangé ou sauté retiré de la liste.")
                    : String(localized: "\(logged) repas déjà mangés ou sautés retirés de la liste."),
                systemImage: "fork.knife"
            )
            .font(Theme.text(.footnote))
            .foregroundStyle(Theme.muted)
            .accessibilityIdentifier("loggedMealsRemoved")
        }
        // Stock montré : repas mangés retirés (FR-2728).
        StockButton(plan: plan, count: PlanStore.shownStock(PlanStore.stockEntries(for: plan, in: context), for: plan, in: context).count)
    }
}

/// Accès au stock (FR-2722, FR-2725) : ce qu'on a déjà, déduit de la liste. Bouton bien visible plutôt qu'une icône
/// dans la barre ; le détail vit sur l'écran « Ton stock ».
private struct StockButton: View {
    let plan: WeeklyPlan?
    let count: Int

    var body: some View {
        NavigationLink {
            StockView(plan: plan)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "archivebox.fill")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Theme.success)
                    .frame(width: 40, height: 40)
                    .background(Theme.successSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Ton stock")
                        .font(Theme.text(.body, .semibold))
                        .foregroundStyle(Theme.ink)
                    Text(detail)
                        .font(Theme.text(.footnote))
                        .foregroundStyle(Theme.muted)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.muted)
            }
            .card(padding: 12)
            .contentShape(Rectangle())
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

/// Carte d'un rayon avec ses articles.
private struct AisleCard: View {
    let aisle: Aisle
    let items: [ShoppingItem]
    let hacks: [String: PlanHacks.Use]
    let toggle: (ShoppingItem) -> Void
    let ban: (String) -> Void
    let revert: (SmartBuy) -> Void

    var body: some View {
        let sorted = items.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Circle().fill(aisle.dotColor).frame(width: 10, height: 10)
                Text(aisle.label)
                    .font(Theme.text(.subheadline, .bold))
                    .foregroundStyle(Theme.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Text("\(items.filter(\.isChecked).count) sur \(items.count)")
                    .font(Theme.text(.caption))
                    .foregroundStyle(Theme.muted)
            }
            .padding(.vertical, 8)
            ForEach(sorted) { item in
                ShoppingRow(item: item, toggle: { toggle(item) }, ban: ban, hacks: hacks, revert: revert)
                if item.persistentModelID != sorted.last?.persistentModelID {
                    Divider().overlay(Theme.line)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

struct ShoppingRow: View {
    let item: ShoppingItem
    let toggle: () -> Void
    var ban: ((String) -> Void)?
    /// Achats malins du planning (spec 027, FR-2718).
    var hacks: [String: PlanHacks.Use] = [:]
    var revert: ((SmartBuy) -> Void)?
    /// Foyer : riz des restes prévus en quantités du foyer.
    @Query private var members: [HouseholdMember]
    /// Article coché : coche qui saute, petit anneau.
    @State private var checkTick = 0

    /// Achat malin du planning : équivalent moins cher acheté à la place du produit de la recette.
    private var smartBuy: SmartBuy? {
        guard let id = item.key.split(separator: "|").first.map(String.init), let use = hacks[id], use != .declined else { return nil }
        return PriceCatalog.shared.smartBuy(productId: id)
    }

    /// Astuce de congélation d'une ligne de pain (spec 033, FR-3308) ; jours du planning lus seulement pour le pain.
    private func breadTip(_ packing: Packing) -> BreadTip? {
        guard RigidStarch.isBreadLine(key: item.key), let plan = item.plan else { return nil }
        return RigidStarch.freezeTip(
            lineKey: item.key, leftover: packing.leftover, keepsDays: packing.keepsDays, days: plan.sortedDays.map(\.dto),
            accepted: PlanHacks.accepted(planId: plan.id)
        )
    }

    /// Restes de riz prévus (spec 033, FR-3312) : une ligne par paire de repas ; jours du planning lus seulement pour le riz.
    private var riceLeftovers: [String] {
        guard RigidStarch.isRiceLine(key: item.key), let plan = item.plan else { return [] }
        return RiceLeftoverText.shopping(lineKey: item.key, plan: plan, portions: Household.portions(members))
    }

    /// Accepté sur la carte : la ligne dit ce qu'elle remplace ; appliqué d'office, les recettes le nomment déjà.
    private var replaces: Bool {
        item.key.split(separator: "|").first.map { hacks[String($0)] == .accepted } ?? false
    }

    var body: some View {
        let smartBuy = smartBuy
        let name = FoodNames.label(item.name)
        let banned = smartBuy?.original.label ?? item.name
        Button(action: toggle) {
            HStack(spacing: 12) {
                Image(systemName: item.isChecked ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(item.isChecked ? Theme.success : Theme.muted)
                    .contentTransition(.symbolEffect(.replace))
                    .actionPop(checkTick)
                    .actionBurst(checkTick, color: Theme.success, radius: 12)
                let packing = item.packing
                VStack(alignment: .leading, spacing: 2) {
                    // Ligne 1 : produit et prix ; ligne 2 : paquets et reste, sur toute la largeur.
                    HStack(alignment: .firstTextBaseline) {
                        Text(name)
                            .font(Theme.text(.subheadline, .semibold))
                            .strikethrough(item.isChecked)
                            .foregroundStyle(item.isChecked ? Theme.muted : Theme.ink)
                        Spacer(minLength: 8)
                        Text(item.totalQuantity > 0 ? Format.cost(item.costEUR) : String(localized: "Déjà chez toi"))
                            .font(Theme.text(.subheadline, .semibold))
                            .monospacedDigit()
                            .foregroundStyle(item.isChecked ? Theme.muted : Theme.ink)
                    }
                    if item.totalQuantity > 0 {
                        Text(Format.packing(packing, quantity: item.totalQuantity, unit: item.unit))
                            .font(Theme.text(.caption))
                            .monospacedDigit()
                            .foregroundStyle(Theme.muted)
                    }
                    if let smartBuy, item.totalQuantity > 0 {
                        SmartBuyNote(smartBuy: smartBuy, replaces: replaces)
                    }
                    if packing.leftover >= (item.unit == .piece ? 1 : 10) {
                        let rest = Format.quantity(packing.leftover, unit: item.unit)
                        // Conservation du produit une fois entamé (spec 027, FR-2723).
                        Text(!packing.perishable
                            ? String(localized: "Reste \(rest) pour la suite")
                            : packing.keepsDays <= 1
                            ? String(localized: "Reste \(rest), à finir le lendemain de son ouverture")
                            : String(localized: "Reste \(rest), se garde \(packing.keepsDays) jours"))
                            .font(Theme.text(.caption))
                            .foregroundStyle(packing.perishable ? Theme.tomato : Theme.muted)
                    }
                    if item.totalQuantity > 0, let tip = breadTip(packing) {
                        // Pain à la semaine (spec 033, FR-3308).
                        Label(tip == .baguette
                            ? String(localized: "Congèle le reste en morceaux : 5 min au four chaud, elle redevient croustillante.")
                            : String(localized: "Congèle le reste : les tranches passent directement du congélateur au grille-pain."),
                            systemImage: "snowflake")
                            .font(Theme.text(.caption))
                            .foregroundStyle(Theme.muted)
                            .accessibilityIdentifier("breadFreezeTip")
                    }
                    if item.totalQuantity > 0 { RiceLeftoverShoppingNote(lines: riceLeftovers) }
                }
            }
            .frame(minHeight: 44)
            .padding(.vertical, 6)
            .opacity(item.isChecked ? 0.6 : 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onChange(of: item.isChecked) { _, checked in if checked { checkTick += 1 } }
        .sensoryFeedback(.selection, trigger: item.isChecked)
        .contextMenu {
            if let ban {
                Button("Ne plus jamais proposer", systemImage: "nosign", role: .destructive) { ban(banned) }
            }
            if let smartBuy, replaces, let revert {
                Button("Revenir à : \(FoodNames.label(smartBuy.original.label))", systemImage: "arrow.uturn.backward") { revert(smartBuy) }
            }
        }
        .accessibilityAction(named: "Ne plus jamais proposer") { ban?(banned) }
        .accessibilityAddTraits(item.isChecked ? .isSelected : [])
        .accessibilityIdentifier("shopping-\(item.key)")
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

/// Achat malin sur la ligne : préparation, et produit remplacé s'il a été accepté sur la carte.
private struct SmartBuyNote: View {
    let smartBuy: SmartBuy
    let replaces: Bool

    var body: some View {
        Label {
            if replaces {
                Text("Au lieu de : \(FoodNames.label(smartBuy.original.label)). \(SmartBuyText.prep(smartBuy))")
            } else {
                Text(SmartBuyText.prep(smartBuy))
            }
        } icon: {
            Image(systemName: "sparkles")
        }
        .font(Theme.text(.caption, .medium))
        .foregroundStyle(Theme.wheatInk)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Proposition d'achat malin : équivalent, prix au kg paré, préparation ; oui ou non, réponse gardée.
private struct SmartBuyOffer: View {
    let smartBuy: SmartBuy
    let decide: (Bool) -> Void

    var body: some View {
        let level = Prices.shared.level
        VStack(alignment: .leading, spacing: 10) {
            Label("Astuce pour payer moins cher", systemImage: "sparkles")
                .font(Theme.text(.caption, .bold))
                .foregroundStyle(Theme.wheatInk)
            Text("\(FoodNames.label(smartBuy.original.label)) : prends plutôt « \(FoodNames.label(smartBuy.product.label)) »")
                .font(Theme.text(.headline, .bold))
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            let price = Format.money(level.local(smartBuy.perKg))
            let before = Format.money(level.local(smartBuy.originalPerKg))
            Text("Environ \(price) le kg une fois préparé, au lieu de \(before). \(SmartBuyText.prep(smartBuy))")
                .font(Theme.text(.subheadline))
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Button("Oui, je prends") { decide(true) }
                    .buttonStyle(PillButtonStyle())
                    .accessibilityIdentifier("acceptSmartBuy")
                Button("Non merci") { decide(false) }
                    .buttonStyle(PillButtonStyle(prominent: false))
                    .accessibilityIdentifier("declineSmartBuy")
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.wheat.opacity(0.35), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("smartBuyOffer")
    }
}

import ShreddishCore
import SwiftData
import SwiftUI

/// Textes des astuces d'achat (spec 027, FR-2715) : titre, description et prix tirés du catalogue.
enum HackText {
    static func title(_ hack: BudgetHack) -> String {
        switch hack.id {
        case "poulet filet": String(localized: "Poulet entier à découper")
        case "porc filet mignon": String(localized: "Rôti de porc à dégraisser")
        case "gluten ble": String(localized: "Seitan maison")
        case "soja texture": String(localized: "Soja texturé")
        default: FoodNames.label(hack.label)
        }
    }

    /// Préparation et prix : au kg préparé face au morceau courant, ou pour 100 g de protéines face au filet.
    @MainActor
    static func detail(_ hack: BudgetHack) -> String {
        let level = Prices.shared.level
        switch hack.kind {
        case .cut:
            guard let smartBuy = PriceCatalog.shared.smartBuy(productId: hack.id) else { return "" }
            let price = Format.money(level.local(smartBuy.perKg))
            let before = Format.money(level.local(smartBuy.originalPerKg))
            return String(localized: """
                Au lieu de : \(FoodNames.label(smartBuy.original.label)). Environ \(price) le kg une fois préparé, au lieu de \(before).
                """)
                + " " + SmartBuyText.prep(smartBuy)
        case .homemade:
            let how = hack.id == "gluten ble"
                ? String(localized: """
                    Gluten de blé pétri avec du bouillon, 45 min de cuisson sans surveiller, une fois pour plusieurs jours.
                    """) + " " + String(localized: """
                    Pas de gluten en rayon ? Farine à 12 g de protéines ou plus, pétrie puis rincée à l'eau jusqu'à ne \
                    garder que le gluten : plus long, encore moins cher.
                    """)
                : String(localized: "Protéines de soja séchées, réhydratées 10 min dans un bouillon chaud.")
            guard let price = proteinPrice(hack), let filet = filetPrice else { return how }
            return how + " " + String(
                localized: """
                Environ \(Format.money(level.local(price))) les 100 g de protéines, contre \
                \(Format.money(level.local(filet))) pour le filet de poulet.
                """
            )
        }
    }

    /// € pour 100 g de protéines du produit fait maison (euros France).
    private static func proteinPrice(_ hack: BudgetHack) -> Double? {
        guard let name = BudgetGuide.hackProducts[hack.id] else { return nil }
        let guide = BudgetGuide.make(targets: reference, accepted: [hack.id])
        return guide.proteins.first { $0.name == name }?.eurPer100gProtein
    }

    private static var filetPrice: Double? {
        BudgetGuide.make(targets: reference).proteins.first { $0.name == "Filet de poulet" }?.eurPer100gProtein
    }

    /// Cibles quelconques : les prix pour 100 g de protéines n'en dépendent pas.
    private static let reference = MacroTotals(kcal: 2000, proteinG: 150, carbsG: 200, fatG: 70)
}

/// Habitudes d'achat (spec 024, FR-2407) : type de magasin et gamme, facteur sur les prix estimés.
struct ShoppingHabitsSection: View {
    @Environment(\.modelContext) private var context
    @AppStorage(ShoppingHabits.storeKey) private var store = ShoppingHabits.Store.supermarket
    @AppStorage(ShoppingHabits.rangeKey) private var range = ShoppingHabits.Range.mixed

    var body: some View {
        Section {
            Picker("Magasin", selection: $store) {
                Text("Hyper ou supermarché").tag(ShoppingHabits.Store.supermarket)
                Text("Proximité, centre-ville").tag(ShoppingHabits.Store.convenience)
            }
            .accessibilityIdentifier("shoppingStore")
            Picker("Gamme", selection: $range) {
                Text("Premier prix, marque du magasin").tag(ShoppingHabits.Range.budget)
                Text("Un peu de tout").tag(ShoppingHabits.Range.mixed)
                Text("Grandes marques").tag(ShoppingHabits.Range.brands)
            }
            .accessibilityIdentifier("shoppingRange")
        } header: {
            // Pas « Tes courses » : déjà le titre de l'étape de l'onboarding qui montre cette section.
            ListHeader {
                Text("Magasin et gamme")
            }
        } footer: {
            ListFooter {
                Text("""
                Ajuste les prix estimés : la proximité coûte environ 8 % de plus, le premier prix environ 9 % de moins, \
                les grandes marques environ 28 % de plus.
                """)
            }
        }
        .onChange(of: store) { Prices.shared.refresh(in: context) }
        .onChange(of: range) { Prices.shared.refresh(in: context) }
    }
}

/// Astuces d'achat activées ou non (spec 027, FR-2715) : mêmes réponses que la carte des courses.
struct BudgetHacksSection: View {
    @State private var choices = SmartBuyChoices.all()

    var body: some View {
        Section {
            ForEach(BudgetHack.available()) { hack in
                Toggle(isOn: Binding(
                    get: { choices[hack.id] == true },
                    set: { accepted in
                        SmartBuyChoices.set(accepted, for: hack.id)
                        choices = SmartBuyChoices.all()
                    }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(HackText.title(hack)).font(Theme.text(.body, .semibold))
                        Text(HackText.detail(hack)).font(Theme.text(.caption)).foregroundStyle(Theme.muted)
                    }
                }
                .accessibilityIdentifier("hack-\(hack.id)")
            }
        } header: {
            ListHeader {
                Text("Astuces pour payer moins")
            }
        } footer: {
            ListFooter {
                Text("""
                Proposées, jamais imposées : les repas n'en utilisent que si tu les actives. Poulet entier et rôti \
                de porc ne s'appliquent d'office que si ton budget est serré ; sinon ils te sont proposés \
                dans les courses.
                """)
            }
        }
    }
}

/// Astuces proposées avant de générer quand le budget est serré (FR-2715) : celles pas encore répondues qui baissent le
/// minimum, à cocher selon ce que l'utilisateur se sent de faire. Liste figée à l'ouverture (`offers`) : en cocher une
/// ne retire pas les autres.
struct HackOffers: View {
    struct Offer: Equatable {
        let id: String
        /// Baisse du minimum estimée à l'ouverture, astuce seule.
        let gain: Double
    }

    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    let days: Int
    let profile: Profile?
    let preferences: Preferences
    @Binding var offers: [Offer]?
    /// Choix changé : la note du minimum se recalcule.
    let decided: () -> Void
    @State private var choices = SmartBuyChoices.all()

    /// Baisse minimale du minimum pour proposer une astuce.
    static let minGainEur = 1.0

    var body: some View {
        let hacks = BudgetHack.available()
        let shown = (offers ?? []).compactMap { offer in hacks.first { $0.id == offer.id }.map { ($0, offer.gain) } }
        Group {
            if !shown.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Label("Astuces pour tenir ce budget", systemImage: "sparkles")
                        .font(Theme.text(.caption, .bold))
                        .foregroundStyle(Theme.wheatInk)
                    Text("Coche celles que tu te sens de faire.")
                        .font(Theme.text(.subheadline))
                        .foregroundStyle(Theme.muted)
                    ForEach(shown, id: \.0.id) { hack, gain in row(hack, gain: gain) }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.wheat.opacity(0.35), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("hackOffers")
            }
        }
        .onAppear { if offers == nil { offers = proposed() } }
    }

    private func row(_ hack: BudgetHack, gain: Double) -> some View {
        let isOn = choices[hack.id] == true
        return Button {
            // Décochée : de nouveau sans réponse, reproposée la prochaine fois.
            SmartBuyChoices.set(isOn ? nil : true, for: hack.id)
            choices = SmartBuyChoices.all()
            decided()
        } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(isOn ? Theme.accent : Theme.muted)
                VStack(alignment: .leading, spacing: 4) {
                    Text(HackText.title(hack)).font(Theme.text(.headline, .bold)).foregroundStyle(Theme.ink)
                    Text(HackText.detail(hack)).font(Theme.text(.subheadline)).foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Environ \(Format.money(gain, whole: true)) de moins sur le minimum.")
                        .font(Theme.text(.footnote, .semibold)).foregroundStyle(Theme.ink)
                }
                .multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityIdentifier("acceptHack-\(hack.id)")
    }

    /// Astuces sans réponse qui, seules, baissent le minimum d'au moins `minGainEur`.
    private func proposed() -> [Offer] {
        guard let base = BudgetFloor.minimum(
            days: days, profile: profile, preferences: preferences, clock: model.clock, in: context
        ) else { return [] }
        return BudgetHack.available().filter { choices[$0.id] == nil }.compactMap { hack in
            guard let with = BudgetFloor.minimum(
                days: days, profile: profile, preferences: preferences, clock: model.clock, in: context, accepting: [hack.id]
            ), base - with >= Self.minGainEur else { return nil }
            return Offer(id: hack.id, gain: base - with)
        }
    }
}

/// Astuce d'économie du jour sur l'accueil (FR-2716) : une par jour, masquée jusqu'au lendemain.
struct SavingTipCard: View {
    let today: LocalDay
    @AppStorage("savingTipHiddenDay") private var hiddenDay = 0

    static var tips: [LocalizedStringKey] {
        [
            "Premier prix ou marque du magasin : riz, pâtes, conserves et surgelés y coûtent souvent jusqu'à 40 % de moins.",
            "Légumes surgelés : même apport que le frais, rien ne se perd, souvent moins chers au kg.",
            "Lentilles, pois chiches, haricots secs : environ 4 fois moins chers que le poulet pour la même quantité de protéines.",
            "Rayon des dates courtes : viande et laitages souvent bien remisés, à congeler le jour même.",
            "Gros formats pour ce qui se garde (riz, pâtes, avoine, huile) : le reste passe à la semaine suivante.",
            """
            Whey : pratique, mais à son prix courant elle revient au prix du filet de poulet par gramme de protéines. \
            Intéressante en promo seulement.
            """,
            "Poulet entier, rôti de porc, seitan maison : des astuces à activer dans Préférences repas, jamais imposées.",
        ]
    }

    var body: some View {
        if hiddenDay != today.key {
            let tips = Self.tips
            HStack(alignment: .top) {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Astuce économie").font(Theme.text(.caption, .bold)).foregroundStyle(Theme.wheatInk)
                        Text(tips[today.julianDayNumber % tips.count]).font(Theme.text(.subheadline)).foregroundStyle(Theme.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } icon: {
                    Image(systemName: "lightbulb.fill").foregroundStyle(Theme.wheatInk)
                }
                Spacer(minLength: 8)
                // Zone tactile de 44 pt dans le bouton lui-même (un cadre posé autour ne l'agrandit pas).
                Button { hiddenDay = today.key } label: {
                    Label("Masquer", systemImage: "xmark")
                        .labelStyle(.iconOnly)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .foregroundStyle(Theme.muted)
            }
            .card()
            .accessibilityIdentifier("savingTip")
        }
    }
}

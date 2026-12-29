import ShreddishCore
import SwiftData
import SwiftUI

/// Goûts : façon de manger (spec 027, FR-2719), aliments aimés et bannis d'un toucher.
struct TastesPage: View {
    @Bindable var preferences: Preferences
    @State private var isSearching = false

    private enum Taste { case neutral, liked, banned }

    var body: some View {
        SubPage("Goûts", palette: Theme.leaf, spacing: 28) {
            VStack(alignment: .leading, spacing: 12) {
                SectionHead("Comment tu veux manger ?")
                VarietyCard()
            }
            VStack(alignment: .leading, spacing: 12) {
                SectionHead("Aimés et bannis") {
                    HStack(spacing: 6) {
                        Tag(String(preferences.likedFoods.count), icon: "heart", palette: Theme.leaf)
                        Tag(String(preferences.excludedFoods.count), icon: "ban", palette: Theme.action)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(preferences.likedFoods.count) aimés, \(preferences.excludedFoods.count) bannis")
                }
                NoteText("Touche une fois : aimé. Deux fois : jamais proposé.").padding(.horizontal, 4)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 12)], spacing: 12) {
                    ForEach(foods, id: \.self) { tile($0) }
                }
                Button { isSearching = true } label: { IconText("Chercher un aliment", icon: "search") }
                    .buttonStyle(.market(.card))
                    .accessibilityIdentifier("searchTaste")
                NoteText("Tu peux aussi bannir par appui long sur un ingrédient ou un article de courses.").padding(.horizontal, 4)
            }
        }
        .sensoryFeedback(.selection, trigger: preferences.likedFoods.count + preferences.excludedFoods.count * 100)
        .sheet(isPresented: $isSearching) {
            AddItemSheet(
                title: "Chercher un aliment", placeholder: "ex. baguette", suggestions: Self.searchable,
                added: preferences.likedFoods + preferences.excludedFoods, showsArt: true
            ) { food in withAnimation(Motion.snappy) { preferences.likedFoods.append(food) } }
        }
    }

    private static let searchable = Array(NSOrderedSet(array: Suggestions.foods + PriceCatalog.shared.products.map(\.label))) as? [String]
        ?? Suggestions.foods

    /// Ordre stable pendant la visite : suggestions, puis aliments ajoutés par la recherche ou bannis ailleurs.
    private var foods: [String] {
        let popular = Array(Suggestions.foods.prefix(30))
        let known = Set(popular.map(TextNormalizer.basic))
        return (preferences.likedFoods + preferences.excludedFoods).filter { !known.contains(TextNormalizer.basic($0)) } + popular
    }

    private func taste(_ food: String) -> Taste {
        let key = TextNormalizer.basic(food)
        if preferences.likedFoods.contains(where: { TextNormalizer.basic($0) == key }) { return .liked }
        return preferences.excludedFoods.contains { TextNormalizer.basic($0) == key } ? .banned : .neutral
    }

    private func cycle(_ food: String) {
        let key = TextNormalizer.basic(food), current = taste(food)
        preferences.likedFoods.removeAll { TextNormalizer.basic($0) == key }
        preferences.excludedFoods.removeAll { TextNormalizer.basic($0) == key }
        switch current {
        case .neutral: preferences.likedFoods.append(food)
        case .liked: preferences.excludedFoods.append(food)
        case .banned: break
        }
    }

    private func tile(_ food: String) -> some View {
        let taste = taste(food), palette = taste == .liked ? Theme.leaf : Theme.action
        return Button { withAnimation(Motion.snappy) { cycle(food) } } label: {
            VStack(spacing: 6) {
                FoodImage(FoodArt.art(for: food), size: 48).grayscale(taste == .banned ? 0.6 : 0).opacity(taste == .banned ? 0.55 : 1)
                Text(verbatim: FoodNames.label(food)).font(Theme.text(.subheadline, .semibold)).foregroundStyle(Theme.ink)
                    .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8)
            }
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, minHeight: 112)
            .background(taste == .neutral ? Theme.card : palette.soft, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(alignment: .topTrailing) {
                if taste != .neutral {
                    Group {
                        if taste == .liked { Image(systemName: "heart.fill").font(.system(size: 16, weight: .bold)) } else { Ico("ban", size: 20) }
                    }
                    .foregroundStyle(palette.ink).padding(10).transition(.scale.combined(with: .opacity))
                }
            }
            .marketShadow()
        }
        .buttonStyle(SpringPressStyle())
        .accessibilityValue(taste == .liked ? "Aimé" : taste == .banned ? "Banni" : "")
        .accessibilityIdentifier("taste-\(food)")
    }
}

/// Façon de manger (spec 027, FR-2719, FR-2720) : automatique selon le budget, routine, équilibré, varié ; une pastille par jour
/// montre combien de plats changent.
struct VarietyCard: View {
    @Environment(AppModel.self) private var model
    @Query private var profiles: [Profile]
    @AppStorage(Variety.storageKey) private var choice = Variety.autoRawValue
    /// Premier lancement : choix seul, sans la semaine d'exemple.
    var isCompact = false

    var body: some View {
        let manual = Variety(rawValue: choice)
        let adapted = profiles.first?.adaptedVariety(clock: model.clock)
        let shown = manual ?? adapted ?? .balanced
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 14) {
                if !isCompact { week(shown) }
                SegmentBar(options: [
                    .init(Variety.autoRawValue, "Auto", id: "variety-auto"), .init(Variety.routine.rawValue, "Routine", id: "variety-routine"),
                    .init(Variety.balanced.rawValue, "Équilibré", id: "variety-balanced"), .init(Variety.varied.rawValue, "Varié", id: "variety-varied"),
                ], selection: $choice)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("varietyPicker")
                if !isCompact {
                    Text(Self.description(shown, auto: manual == nil)).font(Theme.text(.subheadline)).foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .modifier(CardIf(isOn: !isCompact))
            // Choix plus varié que ce que permet le budget : prévenu, comme pour les protéines.
            if let manual, let adapted, manual.rank > adapted.rank {
                NoticeCard(palette: Theme.action, icon: "alert", message: String(localized: """
                    Avec ce réglage, ton budget risque de ne pas suffire. Plus tu manges varié, plus le panier coûte cher.
                    """))
            }
        }
    }

    private struct CardIf: ViewModifier {
        let isOn: Bool
        func body(content: Content) -> some View { if isOn { content.marketCard() } else { content } }
    }

    private func week(_ variety: Variety) -> some View {
        let days: [Int] = switch variety {
        case .routine: [0, 1, 0, 1, 0, 1, 0]
        case .balanced: [0, 1, 2, 0, 1, 3, 2]
        case .varied: [0, 1, 2, 3, 4, 5, 6]
        }
        let colors: [UInt32] = [0xDB5630, 0xE0A020, 0x3B9157, 0x4A80C4, 0x7A56B8, 0xC98A34, 0xD97F6C]
        return HStack(spacing: 0) {
            ForEach(0..<7, id: \.self) { index in
                VStack(spacing: 6) {
                    Circle().fill(Color(hex: colors[days[index]])).padding(6).background(Theme.well, in: Circle()).frame(maxWidth: 42)
                        .aspectRatio(1, contentMode: .fit)
                    Text(verbatim: String(Format.weekdayShort(model.today.adding(days: index)).prefix(2)).capitalizedFirst)
                        .font(Theme.text(.footnote)).foregroundStyle(Theme.muted).lineLimit(1).dynamicTypeSize(...DynamicTypeSize.accessibility1)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .animation(.spring(duration: 0.4), value: variety)
        .accessibilityHidden(true)
    }

    static func description(_ variety: Variety, auto: Bool) -> LocalizedStringKey {
        switch (variety, auto) {
        case (.routine, true): "Selon ton budget, serré pour l'instant : mêmes petits-déjeuners, repas qui reviennent, le moins cher."
        case (.balanced, true): "Selon ton budget : quelques repas qui reviennent, des protéines qui changent au fil de la semaine."
        case (.varied, true): "Selon ton budget, confortable : des repas toujours différents et des protéines variées."
        case (.routine, false):
            "Manger souvent la même chose ne te dérange pas : mêmes petits-déjeuners, repas qui reviennent, le moins cher."
        case (.balanced, false): "Quelques repas qui reviennent, des protéines qui changent au fil de la semaine."
        case (.varied, false): "Des repas toujours différents et plus de protéines variées."
        }
    }
}

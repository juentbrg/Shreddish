import SwiftUI

// Pages du marché (spec 035) : en-tête de couleur au bord festonné, contenu en cartes.

/// Fond d'un en-tête : la teinte monte au-delà du haut de l'écran (rebond du défilement, barre d'état).
private struct FieldBackground: ViewModifier {
    let color: Color

    func body(content: Content) -> some View {
        content.background { color.padding(.top, -1400).padding(.horizontal, -1400) }
    }
}

extension View {
    func marketField(_ palette: MacroPalette) -> some View { modifier(FieldBackground(color: palette.soft)) }

    /// Colonne de lecture centrée, marges de 20 pt.
    func marketColumn(_ width: CGFloat = Theme.readableWidth) -> some View {
        padding(.horizontal, 20).frame(maxWidth: width).frame(maxWidth: .infinity)
    }

    /// Action épinglée en bas d'une page, sur un voile de papier.
    func pinnedAction(@ViewBuilder _ action: () -> some View) -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) {
            ActionRow { action() }
                .marketColumn()
                .padding(.top, 14)
                .padding(.bottom, 10)
                .background {
                    LinearGradient(colors: [Theme.paper.opacity(0), Theme.paper, Theme.paper], startPoint: .top, endPoint: .bottom)
                        .ignoresSafeArea()
                }
        }
    }
}

/// Actions du bas ; clavier sorti : « OK » à côté, seule sortie d'un pavé numérique (le bouton du système les recouvrirait,
/// et manque dans les feuilles).
struct ActionRow<Actions: View>: View {
    @ViewBuilder let actions: Actions
    @State private var isTyping = false

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            VStack(spacing: 8) { actions }.frame(maxWidth: .infinity)
            if isTyping {
                Button("OK") { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
                    .buttonStyle(.market(.ink, hugging: true))
                    .accessibilityIdentifier("keyboardDone")
                    .transition(.opacity)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in show(true) }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in show(false) }
    }

    private func show(_ typing: Bool) {
        withAnimation(.easeOut(duration: 0.2)) { isTyping = typing }
    }
}

/// Bord festonné d'une teinte, qui change en fondu.
struct FieldEdge: View {
    let palette: MacroPalette

    var body: some View {
        Scallops(overhang: 8).fill(palette.soft).frame(height: 16).accessibilityHidden(true)
    }
}

/// Page racine d'un onglet : défilement, en-tête de couleur, barre du bas, accès au profil.
struct RootPage<Header: View, Content: View>: View {
    let tab: AppModel.Tab
    let palette: MacroPalette
    /// Le contenu remonte de cette hauteur sur le champ de couleur (assiette, balance).
    var overlap: CGFloat = 0
    var columns = false
    var spacing: CGFloat = 28
    /// Store rayé au lieu du champ de couleur (Courses).
    var isStall = false
    /// Posé juste au-dessus de la barre du bas (panier).
    var accessory: AnyView?
    @ViewBuilder let header: Header
    @ViewBuilder let content: Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var width: CGFloat = 0
    @State private var isPastHeader = false
    @State private var position = ScrollPosition(edge: .top)
    @State private var showProfile = false

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                if isStall {
                    Awning(pitch: 33, height: 28)
                        .background(alignment: .top) { Theme.awning.frame(height: 1400).padding(.horizontal, -Awning.overhang).offset(y: -1400) }
                    header
                        .marketColumn(Theme.contentWidth(in: width, columns: columns))
                        .padding(.top, 4)
                } else {
                    header
                        .marketColumn(Theme.contentWidth(in: width, columns: columns))
                        .padding(.bottom, overlap)
                        .marketField(palette)
                        // Plateau de la balance posé sur le bord (Suivi).
                        .zIndex(overlap == 0 ? 1 : 0)
                    FieldEdge(palette: palette)
                }
                VStack(alignment: .leading, spacing: spacing) { content }
                    .marketColumn(Theme.contentWidth(in: width, columns: columns))
                    .padding(.top, overlap > 0 ? -(overlap + 16) : 14)
                    .padding(.bottom, 24)
            }
            // Un texte qui change le fait d'un coup, sans fondu recalculé à chaque image ; les chiffres qui roulent gardent leur effet.
            .contentTransition(.identity)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.5), value: palette.key)
        }
        .scrollPosition($position)
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.paper.ignoresSafeArea())
        .overlay(alignment: .top) { statusVeil }
        .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top > 60 } action: { _, past in
            withAnimation(.easeOut(duration: 0.2)) { isPastHeader = past }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .modifier(MarketDock(tab: tab, accessory: accessory))
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(isPresented: $showProfile) { ProfilePage() }
        .background {
            TabSignals(tab: tab) { withAnimation(Motion.snappy) { position.scrollTo(edge: .top) } } profile: { showProfile = true }
        }
        .environment(\.openProfile, OpenProfile { showProfile = true })
    }

    /// Voile sous la barre d'état une fois l'en-tête passé : l'heure reste lisible sur le contenu.
    private var statusVeil: some View {
        LinearGradient(
            colors: [Theme.paper, Theme.paper.opacity(0.9), Theme.paper.opacity(0)], startPoint: .top, endPoint: .bottom
        )
        .frame(height: 14)
        .background(alignment: .top) { Theme.paper.frame(height: 200).offset(y: -200) }
        .opacity(isPastHeader ? 1 : 0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

extension View {
    /// Passe à vrai une fois la page affichée : la suite, sous l'écran ou lourde à construire, vient juste après.
    func settles(_ isSettled: Binding<Bool>) -> some View {
        task {
            guard !isSettled.wrappedValue else { return }
            try? await Task.sleep(for: .milliseconds(30))
            isSettled.wrappedValue = true
        }
    }
}

/// Onglet touché de nouveau, profil demandé depuis la barre latérale : écoutés à part, la page entière ne se redessine pas.
private struct TabSignals: View {
    let tab: AppModel.Tab
    let toTop: () -> Void
    let profile: () -> Void
    @Environment(AppModel.self) private var model

    var body: some View {
        Color.clear
            .onChange(of: model.tabReselected) { if model.selectedTab == tab { toTop() } }
            .onChange(of: model.profileRequested) { if model.selectedTab == tab { profile() } }
            .accessibilityHidden(true)
    }
}

/// Page sur deux colonnes, sans `RootPage` : profil ouvert depuis la barre latérale.
struct RailProfile: ViewModifier {
    let tab: AppModel.Tab
    @Environment(AppModel.self) private var model
    @State private var showProfile = false

    func body(content: Content) -> some View {
        content
            .navigationDestination(isPresented: $showProfile) { ProfilePage() }
            .onChange(of: model.profileRequested) {
                if model.selectedTab == tab { showProfile = true }
            }
    }
}

/// Destination du profil, sans propriété : toujours égale à elle-même. `SettingsView` porte des requêtes et des réglages que
/// SwiftUI juge différents à chaque comparaison : cause probable d'une navigation relancée sans fin, vue une fois en test.
private struct ProfilePage: View {
    var body: some View { SettingsView() }
}

/// Ouvre le profil depuis l'en-tête d'un onglet.
struct OpenProfile {
    var action: () -> Void = {}
    func callAsFunction() { action() }
}

extension EnvironmentValues {
    @Entry var openProfile = OpenProfile()
    /// Fenêtre large (iPad) : barre latérale, le profil y est déjà.
    @Entry var hasSideRail = false
}

/// Titre d'un onglet et ses actions, profil compris.
struct RootTitle<Actions: View>: View {
    let title: Text
    var subtitle: String?
    var ink: Color = Theme.muted
    var size: CGFloat = 34
    @ViewBuilder let actions: Actions
    @Environment(\.openProfile) private var openProfile
    @Environment(\.hasSideRail) private var hasSideRail

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                title
                    .font(Theme.display(size, .heavy, relativeTo: .title))
                    .tracking(-size * 0.025)
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("rootTitle")
                if let subtitle {
                    Text(verbatim: subtitle).font(Theme.text(.footnote)).foregroundStyle(ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            actions
            if !hasSideRail {
                RoundButton("Profil et réglages", icon: "user") { openProfile() }
                    .accessibilityIdentifier("openProfile")
            }
        }
        .padding(.top, 8)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

/// Sous-page : grand titre sur un champ de couleur, dessin posé sur le bord ; barre système (retour, balayage) gardée,
/// titre rappelé dans la barre une fois l'en-tête passé.
struct SubPage<Content: View>: View {
    let title: Text
    var subtitle: String?
    var palette: MacroPalette = Theme.budget
    var art: String?
    /// Grand pictogramme à la place du dessin.
    var icon: String?
    /// Mascotte à la place du dessin.
    var mood: RadishMood?
    /// Bandeau pleine largeur sous le titre, à la place du bord dentelé.
    var hero: AnyView?
    var columns = false
    var spacing: CGFloat = 20
    @ViewBuilder let content: Content
    @State private var width: CGFloat = 0
    @State private var isPastTitle = false

    init(
        _ title: LocalizedStringKey, subtitle: String? = nil, palette: MacroPalette = Theme.budget, art: String? = nil,
        icon: String? = nil, mood: RadishMood? = nil, hero: AnyView? = nil, columns: Bool = false, spacing: CGFloat = 20, @ViewBuilder content: () -> Content
    ) {
        self.title = Text(title)
        self.subtitle = subtitle
        self.palette = palette
        self.art = art
        self.icon = icon
        self.mood = mood
        self.hero = hero
        self.columns = columns
        self.spacing = spacing
        self.content = content()
    }

    init(
        verbatim title: String, subtitle: String? = nil, palette: MacroPalette = Theme.budget, art: String? = nil,
        columns: Bool = false, spacing: CGFloat = 20, @ViewBuilder content: () -> Content
    ) {
        self.title = Text(verbatim: title)
        self.subtitle = subtitle
        self.palette = palette
        self.art = art
        self.columns = columns
        self.spacing = spacing
        self.content = content()
    }

    private var hasDrawing: Bool { art != nil || icon != nil || mood != nil }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 7) {
                    title
                        .font(Theme.display(34, .heavy, relativeTo: .largeTitle))
                        .tracking(-0.85)
                        .foregroundStyle(Theme.ink)
                        // « Abonnement », « Historique » : entiers à côté du dessin.
                        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                        .accessibilityAddTraits(.isHeader)
                    if let subtitle {
                        Text(verbatim: subtitle).font(Theme.text(.subheadline)).foregroundStyle(palette.ink)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: hasDrawing ? 62 : 40, alignment: .leading)
                .padding(.trailing, hasDrawing ? 108 : 0)
                .padding(.top, 4)
                .padding(.bottom, subtitle == nil ? 14 : 18)
                .overlay(alignment: .bottomTrailing) {
                    if let art { FoodImage(art, size: 104).offset(x: 6, y: 28).modifier(Bob()) }
                    if let mood { RadishView(height: 150, mood: mood).rotationEffect(.degrees(16)).modifier(Bob()).offset(y: 34) }
                    if let icon { Ico(icon, size: 78).foregroundStyle(palette.bar).modifier(Sway()).offset(x: -4) }
                }
                .marketColumn(Theme.contentWidth(in: width, columns: columns))
                .marketField(palette)
                .zIndex(hasDrawing ? 1 : 0)
                if let hero { hero } else { FieldEdge(palette: palette) }
                VStack(alignment: .leading, spacing: spacing) { content }
                    .marketColumn(Theme.contentWidth(in: width, columns: columns))
                    .padding(.top, hasDrawing ? 22 : 16)
                    .padding(.bottom, 32)
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.paper.ignoresSafeArea())
        .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top > 48 } action: { _, past in
            withAnimation(.easeOut(duration: 0.2)) { isPastTitle = past }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .navigationTitle(title)
        .toolbarTitleDisplayMode(.inline)
        .toolbarBackgroundVisibility(isPastTitle ? .automatic : .hidden, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .principal) {
                title
                    .font(Theme.display(17, .bold, relativeTo: .headline))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .opacity(isPastTitle ? 1 : 0)
                    .accessibilityHidden(true)
            }
        }
    }
}

/// Dessin qui respire : flotte de quelques points ; immobile si les animations sont réduites.
struct Bob: ViewModifier {
    var distance: CGFloat = 5
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var up = false

    func body(content: Content) -> some View {
        content
            .offset(y: up ? -distance : 0)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 1.9).repeatForever(autoreverses: true)) { up = true }
            }
    }
}

/// Dessin qui se balance doucement.
struct Sway: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var right = false

    func body(content: Content) -> some View {
        content
            .rotationEffect(.degrees(reduceMotion ? 0 : right ? 3 : -3))
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 2).repeatForever(autoreverses: true)) { right = true }
            }
    }
}

// MARK: Feuilles

/// Feuille : titre à gauche, fermer à droite, contenu, action pleine largeur en bas. Haute comme son contenu.
struct MarketSheet<Content: View, Footer: View>: View {
    let title: Text
    var subtitle: String?
    /// « Annuler » pour une saisie, « Fermer » pour une consultation (lu, et utilisé par les tests).
    var closeLabel: LocalizedStringKey = "Fermer"
    var close: (() -> Void)?
    var spacing: CGFloat = 16
    /// Toujours plein écran (recherche, listes longues).
    var isTall = false
    @ViewBuilder let content: Content
    @ViewBuilder let footer: Footer

    @Environment(\.dismiss) private var dismiss
    @State private var contentHeight: CGFloat = 420
    @State private var chromeHeight: CGFloat = 90
    @State private var footerHeight: CGFloat = 0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: spacing) { content }
                .marketColumn()
                .padding(.top, 14)
                .padding(.bottom, 24)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .top, spacing: 0) {
            header.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { chromeHeight = $0 }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            ActionRow { footer }
                .marketColumn()
                .padding(.bottom, footerHeight > 0 ? 12 : 0)
                .background(Theme.paper.ignoresSafeArea())
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { footerHeight = $0 }
        }
        .background(Theme.paper.ignoresSafeArea())
        .presentationDetents(isTall ? [.large] : [.height(contentHeight + chromeHeight + footerHeight)])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(36)
        .presentationBackground(Theme.paper)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                title
                    .font(Theme.display(26, .heavy, relativeTo: .title2))
                    .tracking(-0.6)
                    .foregroundStyle(Theme.ink)
                    // Déjà grand : « particulière », « Mensurations » restent entiers.
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
                RoundButton(closeLabel, icon: "x", kind: .well) { if let close { close() } else { dismiss() } }
            }
            .frame(minHeight: 52)
            if let subtitle {
                Text(verbatim: subtitle).font(Theme.text(.subheadline)).foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .marketColumn()
        .padding(.top, 22)
        .padding(.bottom, 2)
        .background(Theme.paper)
    }
}

extension MarketSheet {
    init(
        _ title: LocalizedStringKey, subtitle: String? = nil, closeLabel: LocalizedStringKey = "Fermer", close: (() -> Void)? = nil,
        spacing: CGFloat = 16, isTall: Bool = false, @ViewBuilder content: () -> Content, @ViewBuilder footer: () -> Footer
    ) {
        self.init(
            title: Text(title), subtitle: subtitle, closeLabel: closeLabel, close: close, spacing: spacing, isTall: isTall,
            content: content, footer: footer
        )
    }

    init(
        verbatim title: String, subtitle: String? = nil, closeLabel: LocalizedStringKey = "Fermer", close: (() -> Void)? = nil,
        spacing: CGFloat = 16, isTall: Bool = false, @ViewBuilder content: () -> Content, @ViewBuilder footer: () -> Footer
    ) {
        self.init(
            title: Text(verbatim: title), subtitle: subtitle, closeLabel: closeLabel, close: close, spacing: spacing, isTall: isTall,
            content: content, footer: footer
        )
    }
}

extension MarketSheet where Footer == EmptyView {
    init(
        _ title: LocalizedStringKey, subtitle: String? = nil, closeLabel: LocalizedStringKey = "Fermer", close: (() -> Void)? = nil,
        spacing: CGFloat = 16, isTall: Bool = false, @ViewBuilder content: () -> Content
    ) {
        self.init(
            title: Text(title), subtitle: subtitle, closeLabel: closeLabel, close: close, spacing: spacing, isTall: isTall,
            content: content, footer: { EmptyView() }
        )
    }

    init(
        verbatim title: String, subtitle: String? = nil, closeLabel: LocalizedStringKey = "Fermer", close: (() -> Void)? = nil,
        spacing: CGFloat = 16, isTall: Bool = false, @ViewBuilder content: () -> Content
    ) {
        self.init(
            title: Text(verbatim: title), subtitle: subtitle, closeLabel: closeLabel, close: close, spacing: spacing, isTall: isTall,
            content: content, footer: { EmptyView() }
        )
    }
}

/// Confirmation : une seule forme dans toute l'app. Dessin, question, conséquence, deux boutons.
struct ConfirmSheet: View {
    enum Glyph {
        case food(String)
        case icon(String)
    }

    let glyph: Glyph
    var palette: MacroPalette = Theme.action
    let title: Text
    let message: Text
    var confirm: LocalizedStringKey?
    var confirmKind = MarketButtonStyle.Kind.primary
    var cancel: LocalizedStringKey? = "Annuler"
    var confirmID: String?
    var action: () -> Void = {}
    var onCancel: () -> Void = {}
    @Environment(\.dismiss) private var dismiss
    @State private var height: CGFloat = 420

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                Group {
                    switch glyph {
                    case .food(let name): FoodImage(name, size: 86).modifier(Bob())
                    case .icon(let name): Ico(name, size: 58).foregroundStyle(palette.ink)
                    }
                }
                .frame(width: 128, height: 128)
                .background(palette.soft, in: Circle())
                .padding(.bottom, 18)
                title
                    .font(Theme.display(29, .heavy, relativeTo: .title))
                    .tracking(-0.7)
                    .foregroundStyle(Theme.ink)
                    .accessibilityAddTraits(.isHeader)
                message
                    .font(Theme.text(.body))
                    .foregroundStyle(Theme.muted)
                    .padding(.top, 10)
                    .padding(.horizontal, 8)
                    .padding(.bottom, 22)
                VStack(spacing: 8) {
                    if let confirm {
                        Button(confirm) {
                            dismiss()
                            action()
                        }
                        .buttonStyle(.market(confirmKind))
                        .modifier(OptionalIdentifier(id: confirmID))
                    }
                    if let cancel {
                        Button(cancel) {
                            dismiss()
                            onCancel()
                        }
                        .buttonStyle(.market(.calm))
                    }
                }
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .marketColumn()
            .padding(.top, 38)
            .padding(.bottom, 12)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationDetents([.height(height)])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(36)
        .presentationBackground(Theme.paper)
    }
}

/// Mascotte sur sa pastille : dort quand rien n'est prévu, s'étonne quand rien n'est trouvé, sourit quand tout va bien.
struct RadishBadge: View {
    let mood: RadishMood
    var side: CGFloat = 210

    var body: some View {
        RadishView(height: side * 1.12, mood: mood)
            .rotationEffect(.degrees(mood == .asleep ? 32 : 12))
            .modifier(Bob())
            .frame(width: side, height: side)
            .background { Circle().fill(Theme.gold.soft) }
            .padding(.top, side * 0.06)
            .accessibilityHidden(true)
    }
}

/// État vide : mascotte, titre, phrase, action.
struct EmptyPlate<Actions: View>: View {
    var mood = RadishMood.surprised
    let title: LocalizedStringKey
    let message: Text
    @ViewBuilder let actions: Actions

    var body: some View {
        VStack(spacing: 0) {
            RadishBadge(mood: mood)
            Text(title)
                .font(Theme.display(30, .heavy, relativeTo: .title))
                .tracking(-0.7)
                .foregroundStyle(Theme.ink)
                .padding(.top, 26)
                .accessibilityAddTraits(.isHeader)
            message
                .font(Theme.text(.body))
                .foregroundStyle(Theme.muted)
                .padding(.top, 8)
                .padding(.bottom, 20)
            actions
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity)
    }
}

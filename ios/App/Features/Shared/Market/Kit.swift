import SwiftUI

// Composants « marché » (spec 035) : bord festonné, cartes, lignes, boutons, puces, jauges.

/// Bord festonné d'un store de marché, posé sous un champ de couleur.
struct Scallops: Shape {
    /// Largeur visée d'un feston.
    var pitch: CGFloat = 27
    /// Festons ajoutés de chaque côté, hors du cadre : le bord continue sous une colonne d'état latérale (iPhone pliant).
    var overhang = 0

    func path(in rect: CGRect) -> Path {
        let count = max(1, Int((rect.width / pitch).rounded()))
        let step = rect.width / CGFloat(count)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX - CGFloat(overhang) * step, y: rect.minY))
        for index in -overhang..<(count + overhang) {
            let x = rect.minX + CGFloat(index) * step
            path.addQuadCurve(to: CGPoint(x: x + step, y: rect.minY), control: CGPoint(x: x + step / 2, y: rect.minY + rect.height * 2))
        }
        path.closeSubpath()
        return path
    }
}

/// Bande rayée de store, festons ronds (Courses).
struct Awning: View {
    var pitch: CGFloat = 26
    var height: CGFloat = 25
    /// Dépassement de chaque côté, sous une colonne d'état latérale (iPhone pliant).
    static let overhang: CGFloat = 264

    var body: some View {
        Canvas { context, size in
            let width = size.width - Self.overhang * 2
            let count = max(2, Int((width / pitch).rounded()) / 2 * 2 + 1)
            let step = width / CGFloat(count), extra = Int((Self.overhang / step).rounded(.up))
            for index in -extra..<(count + extra) {
                let rect = CGRect(x: Self.overhang + CGFloat(index) * step, y: 0, width: step + 0.5, height: size.height)
                let shape = UnevenRoundedRectangle(bottomLeadingRadius: step / 2, bottomTrailingRadius: step / 2)
                context.fill(shape.path(in: rect), with: .color(index.isMultiple(of: 2) ? Theme.awning : Theme.awningStripe))
            }
        }
        .padding(.horizontal, -Self.overhang)
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

extension Theme {
    /// Toile du store : assez sombre la nuit pour que l'heure reste lisible.
    static let awning = Color(light: 0xCB2C41, dark: 0x8E2434)
    static let awningStripe = Color(light: 0xFFFFFF, dark: 0x2A2E2B)
}

/// Papier d'un ticket de caisse : haut arrondi, bas en dents de scie.
struct ReceiptPaper: Shape {
    var radius: CGFloat = 22
    var tooth: CGFloat = 10

    func path(in rect: CGRect) -> Path {
        let count = max(4, Int((rect.width / (tooth * 2)).rounded())), step = rect.width / CGFloat(count)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY - tooth))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + radius))
        path.addArc(
            center: CGPoint(x: rect.minX + radius, y: rect.minY + radius), radius: radius,
            startAngle: .degrees(180), endAngle: .degrees(270), clockwise: false
        )
        path.addLine(to: CGPoint(x: rect.maxX - radius, y: rect.minY))
        path.addArc(
            center: CGPoint(x: rect.maxX - radius, y: rect.minY + radius), radius: radius,
            startAngle: .degrees(270), endAngle: .degrees(0), clockwise: false
        )
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - tooth))
        for index in 0..<count {
            let x = rect.maxX - CGFloat(index) * step
            path.addLine(to: CGPoint(x: x - step / 2, y: rect.maxY))
            path.addLine(to: CGPoint(x: x - step, y: rect.maxY - tooth))
        }
        path.closeSubpath()
        return path
    }
}

/// Trait pointillé d'un ticket.
struct DashedLine: View {
    var body: some View {
        Line().stroke(Theme.line, style: StrokeStyle(lineWidth: 2, dash: [5, 5])).frame(height: 2).accessibilityHidden(true)
    }

    private struct Line: Shape {
        func path(in rect: CGRect) -> Path {
            Path { $0.move(to: CGPoint(x: rect.minX, y: rect.midY)); $0.addLine(to: CGPoint(x: rect.maxX, y: rect.midY)) }
        }
    }
}

extension View {
    /// Contenu sur papier de ticket.
    func receiptPaper(padding: CGFloat = 18) -> some View {
        self.padding(padding)
            .padding(.bottom, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background { ReceiptPaper().fill(Theme.card).marketShadow() }
    }

    /// Ombre des cartes ; à peine visible la nuit.
    func marketShadow() -> some View {
        shadow(color: Color(light: 0x3C2814, dark: 0x000000).opacity(0.08), radius: 13, y: 8)
    }

    /// Ombre d'un élément flottant (barre, bouton rond).
    func floatingShadow() -> some View {
        shadow(color: Color(light: 0x3C2814, dark: 0x000000).opacity(0.18), radius: 20, y: 12)
    }

    /// Carte blanche, grand arrondi et ombre douce.
    func marketCard(padding: CGFloat = 18, radius: CGFloat = 26) -> some View {
        self.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background { RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Theme.card).marketShadow() }
    }

    /// Carte de couleur, sans ombre.
    func softCard(_ palette: MacroPalette, padding: CGFloat = 18, radius: CGFloat = 26) -> some View {
        self.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.soft, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

/// Titre d'un bloc, avec une note ou une action à droite.
struct SectionHead<Trailing: View>: View {
    let title: Text
    var size: CGFloat = 24
    @ViewBuilder let trailing: Trailing

    init(_ title: LocalizedStringKey, size: CGFloat = 24, @ViewBuilder trailing: () -> Trailing) {
        self.title = Text(title)
        self.size = size
        self.trailing = trailing()
    }

    init(verbatim title: String, size: CGFloat = 24, @ViewBuilder trailing: () -> Trailing) {
        self.title = Text(verbatim: title)
        self.size = size
        self.trailing = trailing()
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 10) {
                head.lineLimit(1)
                Spacer(minLength: 0)
                trailing
            }
            VStack(alignment: .leading, spacing: 2) {
                head.fixedSize(horizontal: false, vertical: true)
                trailing
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minHeight: 32)
        .padding(.horizontal, 4)
    }

    private var head: some View {
        title
            .font(Theme.display(size, .heavy, relativeTo: .title2))
            .tracking(-size * 0.02)
            .foregroundStyle(Theme.ink)
            .accessibilityAddTraits(.isHeader)
    }
}

extension SectionHead where Trailing == EmptyView {
    init(_ title: LocalizedStringKey, size: CGFloat = 24) { self.init(title, size: size) { EmptyView() } }
}

extension SectionHead where Trailing == NoteText {
    init(_ title: LocalizedStringKey, size: CGFloat = 24, note: String) { self.init(title, size: size) { NoteText(note) } }
}

/// Petite note grise.
struct NoteText: View {
    let text: Text

    /// Texte déjà traduit ; un littéral va à l'autre `init` (clé du catalogue).
    @_disfavoredOverload init(_ text: String) { self.text = Text(verbatim: text) }
    init(_ key: LocalizedStringKey) { text = Text(key) }

    var body: some View {
        text
            .font(Theme.text(.footnote))
            .foregroundStyle(Theme.muted)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Lignes d'une même carte, séparées par un filet.
struct RowCard<Content: View>: View {
    var padding: CGFloat = 18
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            Group(subviews: content) { rows in
                ForEach(rows) { row in
                    if row.id != rows.first?.id { Rectangle().fill(Theme.line).frame(height: 1) }
                    row
                }
            }
        }
        .padding(.horizontal, padding)
        .padding(.vertical, 4)
        .background { RoundedRectangle(cornerRadius: 26, style: .continuous).fill(Theme.card).marketShadow() }
    }
}

/// Ligne : pastille, titre, détail, contrôle à droite.
struct MarketRow<Leading: View, Trailing: View>: View {
    let title: Text
    var detail: String?
    var detailColor = Theme.muted
    var minHeight: CGFloat = 60
    @ViewBuilder let leading: Leading
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack(spacing: 13) {
            leading
            VStack(alignment: .leading, spacing: 1) {
                title
                    .font(Theme.text(.body, .semibold))
                    .foregroundStyle(Theme.ink)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                    .fixedSize(horizontal: false, vertical: true)
                if let detail, !detail.isEmpty {
                    Text(verbatim: detail)
                        .font(Theme.text(.footnote))
                        .foregroundStyle(detailColor)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing
        }
        .padding(.vertical, 9)
        .frame(minHeight: minHeight)
        .contentShape(Rectangle())
    }
}

extension MarketRow where Leading == EmptyView {
    init(title: Text, detail: String? = nil, @ViewBuilder trailing: () -> Trailing) {
        self.init(title: title, detail: detail, leading: { EmptyView() }, trailing: trailing)
    }
}

/// Chevron d'une ligne qui ouvre un écran.
struct RowChevron: View {
    var body: some View { Ico("right", size: 18).foregroundStyle(Theme.muted) }
}

/// Ligne d'interrupteur : titre, détail, bascule verte native.
struct ToggleRow: View {
    let title: LocalizedStringKey
    var detail: LocalizedStringKey?
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(Theme.text(.body, .semibold)).foregroundStyle(Theme.ink)
                if let detail {
                    Text(detail).font(Theme.text(.footnote)).foregroundStyle(Theme.muted)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .tint(Color(hex: 0x3B9157))
        .padding(.vertical, 9)
        .frame(minHeight: 60)
    }
}

/// Compteur : moins, valeur, plus.
struct MarketStepper<Value: Strideable & Comparable>: View where Value.Stride: SignedNumeric & Comparable {
    let label: LocalizedStringKey
    @Binding var value: Value
    let range: ClosedRange<Value>
    var step: Value.Stride = 1
    let format: (Value) -> String

    var body: some View {
        HStack(spacing: 4) {
            button("minus", by: -step, enabled: value > range.lowerBound)
            Text(verbatim: format(value))
                .font(Theme.text(.body, .bold))
                .foregroundStyle(Theme.ink)
                .contentTransition(.numericText())
                .frame(minWidth: 40)
                .fixedSize()
            button("plus", by: step, enabled: value < range.upperBound)
        }
        .background(Theme.well, in: Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(label))
        .accessibilityValue(Text(verbatim: format(value)))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: change(by: step)
            case .decrement: change(by: -step)
            @unknown default: break
            }
        }
        .sensoryFeedback(.selection, trigger: value)
    }

    private func button(_ icon: String, by delta: Value.Stride, enabled: Bool) -> some View {
        Button { change(by: delta) } label: {
            Ico(icon, size: 18)
                .foregroundStyle(enabled ? Theme.ink : Theme.muted.opacity(0.5))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .buttonRepeatBehavior(.enabled)
        .disabled(!enabled)
    }

    private func change(by delta: Value.Stride) {
        withAnimation(Motion.snappy) { value = min(max(value.advanced(by: delta), range.lowerBound), range.upperBound) }
    }
}

// MARK: Boutons

/// Bouton pleine largeur du marché, qui s'enfonce avec un ressort.
struct MarketButtonStyle: ButtonStyle {
    enum Kind {
        /// Action principale, tomate.
        case primary
        /// Carte blanche avec ombre.
        case card
        /// Creux beige.
        case calm
        /// Destructif.
        case danger
        /// Encre foncée.
        case ink
        /// Encre d'une teinte (« Un verre », « Remplacer les 2 repas »).
        case tinted(MacroPalette)
    }

    var kind = Kind.primary
    var small = false
    /// Largeur du contenu au lieu de toute la ligne.
    var hugging = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let colors = colors
        configuration.label
            .font(Theme.text(small ? .subheadline : .body, .bold))
            .multilineTextAlignment(.center)
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            .foregroundStyle(isEnabled ? colors.ink : Theme.muted)
            .padding(.horizontal, small ? 17 : hugging ? 20 : 22)
            .padding(.vertical, small ? 6 : 10)
            .frame(maxWidth: hugging ? nil : .infinity, minHeight: small ? 44 : 56)
            .background {
                let shape = RoundedRectangle(cornerRadius: small ? 22 : 28, style: .continuous)
                if case .card = kind, isEnabled {
                    shape.fill(colors.fill).marketShadow()
                } else {
                    shape.fill(isEnabled ? colors.fill : Theme.well)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: small ? 22 : 28, style: .continuous))
            .scaleEffect(!reduceMotion && configuration.isPressed ? 0.95 : 1)
            .opacity(reduceMotion && configuration.isPressed ? 0.8 : 1)
            .animation(.spring(duration: 0.28, bounce: 0.5), value: configuration.isPressed)
    }

    private var colors: (fill: Color, ink: Color) {
        switch kind {
        case .primary: (Theme.accent, Theme.onAccent)
        case .card: (Theme.card, Theme.ink)
        case .calm: (Theme.well, Theme.ink)
        case .danger: (Theme.radishSoft, Theme.radishInk)
        case .ink: (Theme.ink, Theme.paper)
        case .tinted(let palette): (palette.ink, palette.soft)
        }
    }
}

extension ButtonStyle where Self == MarketButtonStyle {
    static var market: MarketButtonStyle { MarketButtonStyle() }
    static func market(_ kind: MarketButtonStyle.Kind, small: Bool = false, hugging: Bool = false) -> MarketButtonStyle {
        MarketButtonStyle(kind: kind, small: small, hugging: hugging)
    }
}

/// Libellé d'un bouton : pictogramme au trait et texte.
struct IconText: View {
    let title: Text
    let icon: String
    var size: CGFloat = 21

    init(_ title: LocalizedStringKey, icon: String, size: CGFloat = 21) {
        self.title = Text(title)
        self.icon = icon
        self.size = size
    }

    init(verbatim title: String, icon: String, size: CGFloat = 21) {
        self.title = Text(verbatim: title)
        self.icon = icon
        self.size = size
    }

    var body: some View {
        HStack(spacing: 9) {
            Ico(icon, size: size)
            title
        }
    }
}

/// Rond de 44 pt : pictogramme seul, libellé lu.
struct RoundLabel: View {
    enum Kind { case card, well, accent, clear }

    let icon: String
    var kind = Kind.card
    var tint: Color?
    var side: CGFloat = 44
    var iconSize: CGFloat = 22

    var body: some View {
        Ico(icon, size: iconSize)
            .foregroundStyle(tint ?? (kind == .accent ? Theme.onAccent : Theme.ink))
            .frame(width: side, height: side)
            .background {
                switch kind {
                case .card: Circle().fill(Theme.card).marketShadow()
                case .well: Circle().fill(Theme.well)
                case .accent: Circle().fill(Theme.accent)
                case .clear: Color.clear
                }
            }
            .contentShape(Circle())
    }
}

struct RoundButton: View {
    let label: LocalizedStringKey
    let icon: String
    var kind = RoundLabel.Kind.card
    var tint: Color?
    var side: CGFloat = 44
    let action: () -> Void

    init(
        _ label: LocalizedStringKey, icon: String, kind: RoundLabel.Kind = .card, tint: Color? = nil, side: CGFloat = 44,
        action: @escaping () -> Void
    ) {
        self.label = label
        self.icon = icon
        self.kind = kind
        self.tint = tint
        self.side = side
        self.action = action
    }

    var body: some View {
        Button(action: action) { RoundLabel(icon: icon, kind: kind, tint: tint, side: side) }
            .buttonStyle(SpringPressStyle())
            .accessibilityLabel(Text(label))
    }
}

/// Enfoncement franc avec ressort : ronds, puces, tuiles.
struct SpringPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(!reduceMotion && configuration.isPressed ? 0.93 : 1)
            .opacity(reduceMotion && configuration.isPressed ? 0.7 : 1)
            .animation(.spring(duration: 0.28, bounce: 0.5), value: configuration.isPressed)
    }
}

// MARK: Pastilles, puces, choix

/// Pastille d'état.
struct Tag: View {
    let text: Text
    var icon: String?
    var palette: MacroPalette = Theme.budget

    /// Texte déjà traduit ; un littéral va à l'autre `init` (clé du catalogue).
    @_disfavoredOverload init(_ text: String, icon: String? = nil, palette: MacroPalette = Theme.budget) {
        self.text = Text(verbatim: text)
        self.icon = icon
        self.palette = palette
    }

    init(_ key: LocalizedStringKey, icon: String? = nil, palette: MacroPalette = Theme.budget) {
        text = Text(key)
        self.icon = icon
        self.palette = palette
    }

    var body: some View {
        HStack(spacing: 5) {
            if let icon { Ico(icon, size: 15) }
            text.fixedSize(horizontal: false, vertical: true)
        }
        .font(Theme.text(.footnote, .bold))
        .foregroundStyle(palette.ink)
        .padding(.horizontal, 11)
        .padding(.vertical, 5)
        .frame(minHeight: 28)
        // Arrondi complet sur une ligne, pas de disque sur trois (très grande police).
        .background(palette.soft, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
    }
}

/// Puce à toucher ; encre foncée quand elle est choisie.
struct ChipLabel: View {
    let text: Text
    let isOn: Bool
    var art: String?
    var icon: String?
    /// Sur une carte : fond creux au lieu du blanc.
    var inset = false

    var body: some View {
        HStack(spacing: 7) {
            if let art { FoodImage(art, size: 26) }
            if let icon { Ico(icon, size: 18) }
            text.lineLimit(1)
        }
        .font(Theme.text(.subheadline, .semibold))
        .foregroundStyle(isOn ? Theme.paper : Theme.ink)
        .padding(.leading, art == nil ? 16 : 10)
        .padding(.trailing, 16)
        .frame(minHeight: 44)
        .background {
            if isOn {
                Capsule().fill(Theme.ink)
            } else if inset {
                Capsule().fill(Theme.well)
            } else {
                Capsule().fill(Theme.card).marketShadow()
            }
        }
        .contentShape(Capsule())
    }
}

struct ChipButton: View {
    let text: Text
    let isOn: Bool
    var art: String?
    var icon: String?
    var inset = false
    let action: () -> Void

    init(
        _ title: LocalizedStringKey, isOn: Bool = false, art: String? = nil, icon: String? = nil, inset: Bool = false,
        action: @escaping () -> Void
    ) {
        text = Text(title)
        self.isOn = isOn
        self.art = art
        self.icon = icon
        self.inset = inset
        self.action = action
    }

    init(
        verbatim title: String, isOn: Bool = false, art: String? = nil, icon: String? = nil, inset: Bool = false,
        action: @escaping () -> Void
    ) {
        text = Text(verbatim: title)
        self.isOn = isOn
        self.art = art
        self.icon = icon
        self.inset = inset
        self.action = action
    }

    var body: some View {
        Button(action: action) { ChipLabel(text: text, isOn: isOn, art: art, icon: icon, inset: inset) }
            .buttonStyle(SpringPressStyle())
            .accessibilityAddTraits(isOn ? .isSelected : [])
            .sensoryFeedback(.selection, trigger: isOn)
    }
}

/// Puces à la ligne, autant que la largeur le permet.
struct WrapLayout: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let frames = frames(width: proposal.width ?? .infinity, subviews: subviews)
        return CGSize(width: proposal.width ?? frames.map(\.maxX).max() ?? 0, height: frames.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, frames(width: bounds.width, subviews: subviews)) {
            subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: ProposedViewSize(frame.size))
        }
    }

    private func frames(width: CGFloat, subviews: Subviews) -> [CGRect] {
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0
        return subviews.map { subview in
            var size = subview.sizeThatFits(.unspecified)
            if size.width > width { size = subview.sizeThatFits(ProposedViewSize(width: width, height: nil)) }
            if x > 0, x + size.width > width {
                x = 0
                y += line + lineSpacing
                line = 0
            }
            defer { x += size.width + spacing; line = max(line, size.height) }
            return CGRect(origin: CGPoint(x: x, y: y), size: size)
        }
    }
}

/// Choix exclusif : pastille blanche qui glisse d'un segment à l'autre ; empilé si les libellés ne tiennent pas.
struct SegmentBar<Value: Hashable>: View {
    struct Option: Identifiable {
        let value: Value
        let title: Text
        var id: String?
        var key: Value { value }

        init(_ value: Value, _ title: LocalizedStringKey, id: String? = nil) {
            self.value = value
            self.title = Text(title)
            self.id = id
        }

        init(_ value: Value, verbatim title: String, id: String? = nil) {
            self.value = value
            self.title = Text(verbatim: title)
            self.id = id
        }
    }

    let options: [Option]
    @Binding var selection: Value
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var pill

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 2) { segments(fixed: true) }
            VStack(spacing: 2) { segments(fixed: false) }
        }
        .padding(4)
        .background(Theme.well, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .sensoryFeedback(.selection, trigger: selection)
    }

    private func segments(fixed: Bool) -> some View {
        ForEach(options, id: \.key) { option in
            let isOn = option.value == selection
            Button {
                withAnimation(reduceMotion ? nil : .spring(duration: 0.4, bounce: 0.25)) { selection = option.value }
            } label: {
                option.title
                    .font(Theme.text(.subheadline, .semibold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .fixedSize(horizontal: fixed, vertical: false)
                    .padding(.horizontal, 8)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background {
                        if isOn {
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .fill(Theme.segment)
                                .shadow(color: .black.opacity(0.12), radius: 4, y: 2)
                                .matchedGeometryEffect(id: "pill", in: pill)
                        }
                    }
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isOn ? .isSelected : [])
            .modifier(OptionalIdentifier(id: option.id))
        }
    }
}

/// Identifiant posé seulement s'il existe (tests d'interface).
struct OptionalIdentifier: ViewModifier {
    let id: String?

    func body(content: Content) -> some View {
        if let id { content.accessibilityIdentifier(id) } else { content }
    }
}

// MARK: Coche, jauges, macros

/// Rond à cocher : anneau vide, puis disque vert qui saute.
struct CheckCircle: View {
    let isOn: Bool
    var side: CGFloat = 28

    var body: some View {
        ZStack {
            Circle().fill(isOn ? Theme.check : Theme.card)
            Circle().strokeBorder(isOn ? Theme.check : Theme.muted.opacity(0.45), lineWidth: 2.5)
            Ico("check", size: side * 0.6)
                .foregroundStyle(.white)
                .opacity(isOn ? 1 : 0)
                .scaleEffect(isOn ? 1 : 0.4)
        }
        .frame(width: side, height: side)
        .scaleEffect(isOn ? 1.08 : 1)
        .motion(.spring(duration: 0.35, bounce: 0.55), value: isOn)
        .accessibilityHidden(true)
    }
}

/// Anneau de progression, rempli à l'apparition ; contenu au centre.
struct MarketRing<Center: View>: View {
    let value: Double
    var side: CGFloat = 140
    var lineWidth: CGFloat = 17
    var color: Color = Theme.leaf.bar
    var track: Color = Theme.well
    @ViewBuilder let center: Center
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = 0.0

    var body: some View {
        ZStack {
            Circle().inset(by: lineWidth / 2).stroke(track, lineWidth: lineWidth)
            Circle().inset(by: lineWidth / 2).trim(from: 0, to: min(max(reduceMotion ? value : shown, 0), 1))
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            center.lineLimit(1).minimumScaleFactor(0.5).padding(lineWidth + 6).dynamicTypeSize(...DynamicTypeSize.xxLarge)
        }
        .frame(width: side, height: side)
        .onAppear { withAnimation(.spring(duration: 0.9, bounce: 0.15)) { shown = value } }
        .onChange(of: value) { _, new in withAnimation(.spring(duration: 0.6, bounce: 0.2)) { shown = new } }
    }
}

/// Jauge pleine largeur, remplie à l'apparition.
struct MarketBar: View {
    let value: Double
    var fill: Color = Theme.leaf.bar
    var track: Color = Theme.well
    var height: CGFloat = 10

    var body: some View { ProgressBar(value: value, fill: fill, track: track, height: height) }
}

/// Macro en ligne : nom, mangé sur cible, filet de couleur.
struct MacroGauge: View {
    let title: LocalizedStringKey
    let value: Double
    let target: Double?
    let palette: MacroPalette
    /// Quantité sous le nom.
    var isStacked = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Group {
                if isStacked {
                    VStack(alignment: .leading, spacing: 0) {
                        name
                        amount(value)
                    }
                } else {
                    HStack(spacing: 0) {
                        name.fixedSize()
                        Spacer(minLength: 5)
                        // Place gardée pour la cible atteinte : même disposition du premier au dernier repas.
                        ZStack(alignment: .trailing) {
                            amount(target ?? value).hidden()
                            amount(value)
                        }
                        .fixedSize()
                    }
                }
            }
            .lineLimit(1)
            if let target, target > 0 {
                MarketBar(value: value / target, fill: palette.bar, height: 6)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(title))
        .accessibilityValue(Text(verbatim: target.map { "\(Format.grams(value)) / \(Format.grams($0))" } ?? Format.grams(value)))
    }

    private var name: some View {
        Text(title).font(Theme.text(.footnote, .semibold)).foregroundStyle(palette.ink)
    }

    private func amount(_ value: Double) -> some View {
        HStack(spacing: 0) {
            Text(Format.number(value, digits: 0)).fontWeight(.bold).foregroundStyle(Theme.ink).rollingNumber(value)
            if let target { Text(verbatim: "/\(Format.number(target, digits: 0))").foregroundStyle(Theme.muted) }
        }
        .font(Theme.text(.footnote))
    }
}

/// Message coloré : pictogramme ou dessin, titre, texte, actions, croix facultative.
struct NoticeCard<Actions: View>: View {
    var palette: MacroPalette = Theme.action
    var art: String?
    var icon: String?
    var title: String?
    let message: String
    var dismiss: (() -> Void)?
    @ViewBuilder let actions: Actions

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                if let art { FoodImage(art, size: 44) }
                if let icon { Ico(icon, size: 24).foregroundStyle(palette.ink).padding(.top, 1) }
                VStack(alignment: .leading, spacing: 3) {
                    if let title {
                        Text(verbatim: title)
                            .font(Theme.display(20, .bold, relativeTo: .headline))
                            .foregroundStyle(Theme.ink)
                    }
                    Text(verbatim: message)
                        .font(Theme.text(.subheadline))
                        .foregroundStyle(title == nil ? Theme.ink : palette.ink)
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                if let dismiss {
                    RoundButton("Fermer", icon: "x", kind: .clear, action: dismiss).padding(-10)
                }
            }
            actions
        }
        .softCard(palette, padding: 16)
    }
}

extension NoticeCard where Actions == EmptyView {
    init(
        palette: MacroPalette = Theme.action, art: String? = nil, icon: String? = nil, title: String? = nil, message: String,
        dismiss: (() -> Void)? = nil
    ) {
        self.init(palette: palette, art: art, icon: icon, title: title, message: message, dismiss: dismiss) { EmptyView() }
    }
}

/// Champ de saisie arrondi, libellé au-dessus et unité à droite.
struct FieldBox<Field: View>: View {
    var label: LocalizedStringKey?
    var unit: String?
    var icon: String?
    @ViewBuilder let field: Field
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let label {
                Text(label).font(Theme.text(.footnote, .semibold)).foregroundStyle(Theme.muted).padding(.leading, 6)
                    .accessibilityHidden(true)
            }
            HStack(spacing: 10) {
                if let icon { Ico(icon, size: 21).foregroundStyle(Theme.muted) }
                field
                    .focused($focused)
                    .font(Theme.text(.body, .medium))
                    .frame(minHeight: 52)
                if let unit { Text(verbatim: unit).font(Theme.text(.subheadline)).foregroundStyle(Theme.muted).lineLimit(1).fixedSize() }
            }
            .padding(.horizontal, 18)
            .background { RoundedRectangle(cornerRadius: 27, style: .continuous).fill(Theme.card).marketShadow() }
            .overlay(RoundedRectangle(cornerRadius: 27, style: .continuous).strokeBorder(Theme.fat.bar, lineWidth: focused ? 2.5 : 0))
            .contentShape(Rectangle())
            .onTapGesture { focused = true }
        }
    }
}

/// Pictogramme d'un bouton de la barre de navigation, lu par son titre.
struct BarLabel: View {
    let title: LocalizedStringKey
    let icon: String
    var tint = Theme.ink

    var body: some View {
        Label { Text(title) } icon: { Ico(icon, size: 21).foregroundStyle(tint) }
            .labelStyle(.iconOnly)
    }
}

/// Poignée à glisser pour changer l'ordre ; « Monter » et « Descendre » pour VoiceOver.
struct ReorderGrip: View {
    let index: Int
    let count: Int
    /// Hauteur moyenne d'une ligne.
    var rowHeight: CGFloat = 58
    let move: (_ from: Int, _ to: Int) -> Void
    @State private var origin: Int?

    var body: some View {
        Ico("grip", size: 20).foregroundStyle(Theme.muted)
            .frame(width: 36, height: 44)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 4, coordinateSpace: .global)
                    .onChanged { drag in
                        let from = origin ?? index
                        origin = from
                        let target = min(max(from + Int((drag.translation.height / rowHeight).rounded()), 0), count - 1)
                        if target != index { withAnimation(Motion.snappy) { move(index, target) } }
                    }
                    .onEnded { _ in origin = nil }
            )
            .sensoryFeedback(.selection, trigger: index)
            .accessibilityElement()
            .accessibilityLabel("Changer l'ordre")
            .accessibilityAdjustableAction { direction in
                let target = direction == .increment ? index - 1 : index + 1
                if (0..<count).contains(target) { move(index, target) }
            }
    }
}

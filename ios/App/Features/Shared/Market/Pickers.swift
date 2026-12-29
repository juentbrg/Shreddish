import ShreddishCore
import SwiftUI

/// Pastille de valeur qui ouvre le sélecteur du système (heure ou date), posé par-dessus et invisible.
private struct PickerPill<Picker: View>: View {
    let text: String
    @ViewBuilder let picker: Picker

    var body: some View {
        Text(verbatim: text)
            .font(Theme.text(.body, .bold)).foregroundStyle(Theme.ink)
            .contentTransition(.numericText())
            .lineLimit(1)
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .background(Theme.well, in: Capsule())
            .accessibilityHidden(true)
            .overlay { picker.labelsHidden().scaleEffect(x: 1.25, y: 1.3).colorMultiply(.clear) }
            .clipShape(Capsule())
            .contentShape(Capsule())
    }
}

/// Heure d'une journée, en minutes depuis minuit.
struct TimePill: View {
    let label: LocalizedStringKey
    @Binding var minutes: Int

    var body: some View {
        PickerPill(text: Format.clock(minutes)) { DatePicker(label, selection: Self.date($minutes), displayedComponents: .hourAndMinute) }
    }

    static func date(_ minutes: Binding<Int>) -> Binding<Date> {
        Binding(
            get: {
                Calendar.current.date(bySettingHour: minutes.wrappedValue / 60, minute: minutes.wrappedValue % 60, second: 0, of: .now) ?? .now
            },
            set: {
                let parts = Calendar.current.dateComponents([.hour, .minute], from: $0)
                minutes.wrappedValue = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
            }
        )
    }
}

struct DatePill: View {
    let label: LocalizedStringKey
    @Binding var date: Date

    var body: some View {
        PickerPill(text: date.formatted(.dateTime.day().month(.abbreviated).year().locale(Format.locale))) {
            DatePicker(label, selection: $date, in: ...Date.now, displayedComponents: .date).environment(\.locale, Format.locale)
        }
    }
}

/// Ligne à choix unique : titre, détail, rond coché.
struct OptionRow<Leading: View>: View {
    let title: Text
    var detail: String?
    let isOn: Bool
    let action: () -> Void
    @ViewBuilder let leading: Leading

    var body: some View {
        Button(action: action) {
            MarketRow(title: title, detail: detail) { leading } trailing: { CheckCircle(isOn: isOn) }
        }
        .buttonStyle(PressableStyle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
    }
}

extension OptionRow where Leading == EmptyView {
    init(title: Text, detail: String? = nil, isOn: Bool, action: @escaping () -> Void) {
        self.init(title: title, detail: detail, isOn: isOn, action: action) { EmptyView() }
    }
}

/// Ligne « libellé, contrôle » d'une carte ; contrôle dessous en très grande police.
struct ControlRow<Control: View>: View {
    let title: LocalizedStringKey
    var detail: String?
    @ViewBuilder let control: Control
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 10))
        layout {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(Theme.text(.body, .semibold)).foregroundStyle(Theme.ink)
                if let detail { NoteText(detail) }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            control
        }
        .padding(.vertical, 8)
        .frame(minHeight: 60)
    }
}

/// Grande tuile colorée d'un thème, dessins en bas à droite.
struct ThemeTile<Drawing: View>: View {
    let title: LocalizedStringKey
    let detail: String
    let palette: MacroPalette
    var minHeight: CGFloat = 148
    /// Largeur laissée au dessin à droite du texte.
    var inset: CGFloat = 0
    @ViewBuilder let drawing: Drawing

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            // Mot long (« Erinnerungen ») : police réduite plutôt qu'un mot coupé.
            ViewThatFits(in: .horizontal) {
                Text(title).font(Theme.display(22, .bold, relativeTo: .title3)).lineLimit(1)
                Text(title).font(Theme.display(18, .bold, relativeTo: .title3)).lineLimit(1)
                Text(title).font(Theme.display(22, .bold, relativeTo: .title3)).minimumScaleFactor(0.6)
            }
            .tracking(-0.4).foregroundStyle(Theme.ink)
            // « Préférences » tient encore sur une ligne à cette taille.
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            Text(verbatim: detail).font(Theme.text(.subheadline)).foregroundStyle(palette.ink).padding(.trailing, inset)
            Spacer(minLength: 0)
        }
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
        .padding(18)
        .frame(maxWidth: .infinity, minHeight: minHeight, maxHeight: .infinity, alignment: .topLeading)
        .background(alignment: .bottomTrailing) { drawing.accessibilityHidden(true) }
        .background(palette.soft)
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// Deux tuiles côte à côte, de même hauteur ; l'une sous l'autre en très grande police.
struct TilePair<Content: View>: View {
    @ViewBuilder let content: Content
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
        layout { content }.fixedSize(horizontal: false, vertical: true)
    }
}

extension DynamicTypeSize {
    /// Colonnes d'une grille à deux tuiles : une seule en très grande police, sinon les mots sont coupés.
    func tileColumns(spacing: CGFloat) -> [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: spacing), count: isAccessibilitySize ? 1 : 2)
    }
}

/// Initiale d'une personne du foyer dans un rond de couleur.
struct PersonBadge: View {
    let name: String
    /// Rang dans le foyer : 0 pour l'utilisateur.
    let index: Int
    var side: CGFloat = 42

    var body: some View {
        Text(verbatim: name.first.map { String($0).uppercased() } ?? "?")
            .font(Theme.display(side * 0.42, .heavy)).foregroundStyle(.white)
            .frame(width: side, height: side)
            .background(Self.color(index), in: Circle())
            .accessibilityHidden(true)
    }

    static func color(_ index: Int) -> Color {
        let colors: [UInt32] = [0xB9471F, 0x2E7A46, 0xB57A10, 0x2F66AE, 0x6B4AA8, 0x9A3214]
        return Color(hex: colors[index % colors.count])
    }
}

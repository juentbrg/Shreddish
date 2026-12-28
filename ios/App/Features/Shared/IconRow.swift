import SwiftUI

/// Ligne d'un groupe (Réglages, Suivi) : pastille, titre, détail, chevron vers un écran.
struct IconRow<Destination: View>: View {
    let title: LocalizedStringKey
    let detail: String
    let symbol: String
    let tint: Color
    let id: String
    @ViewBuilder let destination: () -> Destination

    init(
        _ title: LocalizedStringKey, detail: String, symbol: String, tint: Color, id: String,
        @ViewBuilder destination: @escaping () -> Destination
    ) {
        self.title = title
        self.detail = detail
        self.symbol = symbol
        self.tint = tint
        self.id = id
        self.destination = destination
    }

    var body: some View {
        NavigationLink(destination: destination) {
            IconRowLabel(title: title, detail: detail, symbol: symbol, tint: tint) {
                Image(systemName: "chevron.right")
                    .font(Theme.text(.footnote, .semibold))
                    .foregroundStyle(Theme.muted)
                    .accessibilityHidden(true)
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }
}

/// Contenu d'une ligne à pastille, avec un contrôle libre à droite.
struct IconRowLabel<Trailing: View>: View {
    let title: LocalizedStringKey
    let detail: String
    let symbol: String
    let tint: Color
    var singleLineTitle = false
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                // Glyphe contrasté sur toutes les pastilles : crème sur couleur foncée (clair), presque noir sur
                // couleur claire (sombre, où Theme.ink devient clair et le blanc disparaissait).
                .foregroundStyle(Theme.onAccent)
                .frame(width: 32, height: 32)
                .background(tint, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(Theme.text(.body, .semibold)).foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: singleLineTitle, vertical: false)
                if !detail.isEmpty {
                    Text(detail).font(Theme.text(.caption)).foregroundStyle(Theme.muted)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            trailing()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .contentShape(Rectangle())
    }
}

/// Carte d'un groupe de lignes.
struct RowGroup<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(spacing: 0, content: content)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

/// Séparateur entre deux lignes d'un groupe, aligné sur le texte.
struct RowDivider: View {
    var body: some View {
        Rectangle().fill(Theme.line).frame(height: 1).padding(.leading, 58)
    }
}

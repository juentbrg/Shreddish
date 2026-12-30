import ShreddishCore
import SwiftUI

/// Partager la liste : par lien à cocher, en texte par rayon, ou vers Rappels ; le résultat de l'envoi s'affiche sur place.
struct ShareListSheet: View {
    @Environment(AppModel.self) private var model
    let plan: WeeklyPlan
    let denied: () -> Void
    @State private var result: (text: String, isError: Bool)?
    @State private var isSending = false

    var body: some View {
        let count = ShoppingExport.toBuy(plan).reduce(0) { $0 + $1.items.count }
        MarketSheet(
            "Partager la liste",
            subtitle: count == 1 ? String(localized: "1 article à acheter") : String(localized: "\(count) articles à acheter")
        ) {
            if let link = ShoppingExport.link(plan, site: model.listSite) {
                ShareLink(item: link, subject: Text(ShoppingExport.title(plan))) {
                    HStack(spacing: 14) {
                        Ico("basket", size: 22).foregroundStyle(Theme.budget.soft).frame(width: 46, height: 46).background(Theme.budget.ink, in: Circle())
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Lien à cocher").font(Theme.text(.body, .bold)).foregroundStyle(Theme.ink)
                            Text("S'ouvre sans l'app. Liste modifiée ensuite : renvoie un lien.")
                                .font(Theme.text(.footnote)).foregroundStyle(Theme.muted)
                        }
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .softCard(Theme.budget)
                }
                .buttonStyle(SpringPressStyle())
                .accessibilityIdentifier("shareAsLink")
            }
            TilePair {
                ShareLink(item: ShoppingExport.text(plan)) { tile("En texte, par rayon", icon: "share", palette: Theme.leaf) }
                    .accessibilityIdentifier("shareAsText")
                Button(action: send) { tile("Vers Rappels", icon: "list", palette: Theme.fat) }
                    .disabled(isSending)
                    .accessibilityIdentifier("sendToReminders")
            }
            .buttonStyle(SpringPressStyle())
            if let result {
                NoticeCard(palette: result.isError ? Theme.action : Theme.leaf, icon: result.isError ? "alert" : "check", message: result.text)
                    .accessibilityIdentifier("remindersResult")
                    .transition(.opacity)
            }
        }
        .sensoryFeedback(.success, trigger: result?.text) { _, _ in result?.isError == false }
    }

    private func tile(_ title: LocalizedStringKey, icon: String, palette: MacroPalette) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Ico(icon, size: 22).foregroundStyle(palette.soft).frame(width: 46, height: 46).background(palette.ink, in: Circle())
            Spacer(minLength: 20)
            Text(title).font(Theme.text(.body, .bold)).foregroundStyle(Theme.ink).multilineTextAlignment(.leading)
        }
        .frame(minHeight: 104)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .softCard(palette)
    }

    private func send() {
        let lines = ShoppingExport.toBuy(plan).flatMap(\.items).map(ShoppingExport.line)
        isSending = true
        Task {
            var outcome: (text: String, isError: Bool)?
            do {
                let added = try await ShoppingExport.sendToReminders(lines)
                outcome = (added == 0
                    ? String(localized: "Liste déjà à jour dans Rappels.")
                    : String(localized: "\(added) articles ajoutés à « Courses Shreddish » dans Rappels."), false)
            } catch ShoppingExport.RemindersError.denied {
                denied()
            } catch {
                outcome = (String(localized: "Envoi vers Rappels impossible."), true)
            }
            isSending = false
            withAnimation(Motion.snappy) { result = outcome }
        }
    }
}

/// Rappels refusé : réglages de l'iPhone, ou retour au partage en texte.
struct RemindersDeniedSheet: View {
    let share: () -> Void
    @Environment(\.openURL) private var openURL

    var body: some View {
        ConfirmSheet(
            glyph: .icon("list"), palette: Theme.fat, title: Text("Accès à Rappels refusé"),
            message: Text("Autorise Shreddish dans les réglages de l'appareil, ou partage la liste en texte."),
            confirm: "Ouvrir les réglages", cancel: "Partager en texte"
        ) {
            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
        } onCancel: { share() }
    }
}

/// Appui long sur un article : revenir au produit de la recette, ou ne plus jamais le proposer.
struct ItemActionsSheet: View {
    let item: ShoppingItem
    let use: [String: PlanHacks.Use]
    /// Courses validées : liste figée.
    let isLocked: Bool
    /// Repas à venir qui contiennent cet aliment.
    let upcoming: (String) -> Int
    let ban: (String) -> Void
    let revert: (SmartBuy) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let smartBuy = item.smartBuy(use), banned = smartBuy?.original.label ?? item.name
        MarketSheet(verbatim: FoodNames.label(item.name)) {
            HStack(spacing: 16) {
                FoodImage(FoodArt.art(for: item.name), size: 72)
                VStack(alignment: .leading, spacing: 3) {
                    if item.totalQuantity > 0 {
                        Text(Format.packing(item.packing, quantity: item.totalQuantity, unit: item.unit))
                            .font(Theme.display(21, .bold, relativeTo: .title3)).foregroundStyle(Theme.ink)
                        Text(Format.cost(item.costEUR)).font(Theme.text(.subheadline)).foregroundStyle(Theme.action.ink)
                    } else {
                        Text("Déjà chez toi").font(Theme.display(21, .bold, relativeTo: .title3)).foregroundStyle(Theme.ink)
                    }
                }
                .monospacedDigit()
            }
            .softCard(Theme.action)
            RowCard {
                if let smartBuy, item.replacesOriginal(use), !isLocked {
                    Button {
                        dismiss()
                        revert(smartBuy)
                    } label: {
                        MarketRow(
                            title: Text("Revenir à : \(FoodNames.label(smartBuy.original.label))"), detail: String(localized: "Astuce acceptée")
                        ) { icon("swap", Theme.budget) } trailing: { EmptyView() }
                    }
                    .accessibilityIdentifier("revertSmartBuy")
                }
                Button { ban(banned) } label: {
                    MarketRow(title: Text("Ne plus jamais proposer"), detail: detail(upcoming(banned))) {
                        icon("ban", Theme.action)
                    } trailing: { EmptyView() }
                }
                .accessibilityIdentifier("banItem")
            }
            .buttonStyle(PressableStyle())
        }
    }

    private func icon(_ name: String, _ palette: MacroPalette) -> some View {
        Ico(name, size: 21).foregroundStyle(palette.ink).frame(width: 42, height: 42)
            .background(palette.soft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func detail(_ count: Int) -> String? {
        switch count {
        case 0: nil
        case 1: String(localized: "1 repas à venir en contient")
        default: String(localized: "\(count) repas à venir en contiennent")
        }
    }
}

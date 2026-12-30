import SwiftUI

#if DEBUG
/// Code d'invitation (spec 031 FR-3110) : saisie, activation auprès du serveur, fin d'accès affichée.
struct InviteCodeView: View {
    @Environment(AppModel.self) private var model
    @State private var code = ""
    @State private var activating = false
    @State private var error: String?
    @FocusState private var typing: Bool

    var body: some View {
        let until = model.subscriptions.hasServerAccess ? model.subscriptions.serverAccessUntil : nil
        SubPage("Code d'invitation", palette: Theme.plum, spacing: 16) {
            if let until {
                VStack(spacing: 12) {
                    Ico("check", size: 58).foregroundStyle(Theme.leaf.ink).frame(width: 128, height: 128)
                        .background(Theme.leaf.soft, in: Circle())
                    Text("IA activée").font(Theme.display(29, .heavy, relativeTo: .title)).tracking(-0.7).foregroundStyle(Theme.ink)
                    Text("Accès à l'IA jusqu'au \(until.formatted(date: .long, time: .omitted))")
                        .font(Theme.text(.body)).foregroundStyle(Theme.muted)
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("inviteActive")
            }
            Text("Saisis le code reçu pour activer l'IA.").font(Theme.text(.body)).foregroundStyle(Theme.muted)
            TextField("XXXX-XXXX-XXXX", text: $code)
                .focused($typing)
                .font(Theme.display(25, .heavy, relativeTo: .title2))
                .multilineTextAlignment(.center)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .submitLabel(.go)
                .onSubmit(activate)
                .frame(minHeight: 82)
                .marketCard(padding: 0)
                .accessibilityIdentifier("inviteCodeField")
            if let error {
                HStack(spacing: 10) {
                    Ico("alert", size: 20)
                    Text(error).font(Theme.text(.subheadline, .semibold)).accessibilityIdentifier("inviteError")
                }
                .foregroundStyle(Theme.radishInk)
            }
            Button(action: activate) { Text(activating ? "…" : String(localized: "Activer")) }
                .buttonStyle(.market)
                .disabled(activating || code.trimmingCharacters(in: .whitespaces).count < 12)
                .accessibilityIdentifier("activateInvite")
            NoteText("Un code par personne, valable sur un seul appareil.").frame(maxWidth: .infinity)
        }
        .onAppear { if until == nil { typing = true } }
    }

    private func activate() {
        guard !activating else { return }
        activating = true
        error = nil
        Task {
            error = await model.redeemInvite(code)
            activating = false
            if error == nil {
                code = ""
                typing = false
            }
        }
    }
}
#endif

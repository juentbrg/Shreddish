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
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let until {
                    Label {
                        Text("Accès à l'IA jusqu'au \(until.formatted(date: .long, time: .omitted))")
                            .font(Theme.text(.body, .semibold))
                    } icon: {
                        Image(systemName: "checkmark.seal.fill").foregroundStyle(Theme.success)
                    }
                    .card()
                    .accessibilityIdentifier("inviteActive")
                }
                VStack(alignment: .leading, spacing: 10) {
                    Text("Saisis le code reçu pour activer l'IA.")
                        .font(Theme.text(.body))
                        .foregroundStyle(Theme.ink)
                    TextField("XXXX-XXXX-XXXX", text: $code)
                        .focused($typing)
                        .font(Theme.display(22, .bold, relativeTo: .title3).monospaced())
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .submitLabel(.go)
                        .onSubmit(activate)
                        .padding(12)
                        .background(Theme.paper, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .accessibilityIdentifier("inviteCodeField")
                    if let error {
                        Text(error).font(Theme.text(.footnote)).foregroundStyle(Theme.tomato)
                            .accessibilityIdentifier("inviteError")
                    }
                    Button(action: activate) {
                        Text(activating ? "…" : String(localized: "Activer"))
                    }
                    .buttonStyle(PillButtonStyle())
                    .disabled(activating || code.trimmingCharacters(in: .whitespaces).count < 12)
                    .accessibilityIdentifier("activateInvite")
                    Text("Un code par personne, valable sur un seul appareil.")
                        .font(Theme.text(.caption))
                        .foregroundStyle(Theme.muted)
                }
                .card()
            }
            .padding(20)
        }
        .paperBackground()
        .navigationTitle("Code d'invitation")
        .navigationBarTitleDisplayMode(.inline)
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

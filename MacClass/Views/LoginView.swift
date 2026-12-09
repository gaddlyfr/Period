import SwiftUI

struct LoginView: View {
    @Environment(AppModel.self) private var model
    @State private var login = ""
    @State private var password = ""

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            Text("Zaloguj się do Librusa")
                .font(.title3.weight(.bold))
                .foregroundStyle(Theme.Colors.textPrimary)
            Text("Użyj loginu i hasła do Librus Synergia (konta ucznia lub rodzica).")
                .font(.callout)
                .foregroundStyle(Theme.Colors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            TextField("Login", text: $login)
                .textFieldStyle(.roundedBorder)
                .textContentType(.username)
            SecureField("Hasło", text: $password)
                .textFieldStyle(.roundedBorder)
                .textContentType(.password)
                .onSubmit(submit)
            Toggle("Zapamiętaj hasło i loguj automatycznie", isOn: Binding(
                get: { model.rememberPassword },
                set: { model.setRememberPassword($0) }
            ))
            .toggleStyle(.checkbox)
            .font(.callout)
            .help(Text("Hasło trafi do Pęku kluczy macOS. Po wyłączeniu trzeba je podać po każdym uruchomieniu MacClass."))

            if let error = model.errorMessage {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(Theme.Colors.warning)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if model.lastDiagnostics != nil {
                Button {
                    model.copyDiagnostics()
                } label: {
                    Label("Kopiuj szczegóły (bez hasła)", systemImage: "doc.on.clipboard")
                }
                .buttonStyle(.borderless)
                .font(.caption)
                .help(Text("Kopiuje trasę logowania: kody HTTP, adresy bez parametrów i nazwy ciasteczek. Bez hasła i bez wartości ciasteczek."))
            }

            HStack {
                Button(action: submit) {
                    if model.isLoggingIn {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("Zaloguj")
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(model.isLoggingIn || login.isEmpty || password.isEmpty)
                .keyboardShortcut(.defaultAction)
                Spacer()
                Button("Wypróbuj na przykładowym planie") { model.enableDemo() }
                    .buttonStyle(.borderless)
                    .font(.callout)
            }

            Label("Hasło trafia wyłącznie do Librusa i do Pęku kluczy na tym Macu. MacClass korzysta z nieoficjalnego API Librusa — jeśli Librus coś zmieni, logowanie może chwilowo przestać działać.", systemImage: "lock.shield")
                .font(.caption)
                .foregroundStyle(Theme.Colors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .card()
        .onAppear {
            if login.isEmpty, let saved = model.savedLogin { login = saved }
        }
    }

    private func submit() {
        guard !login.isEmpty, !password.isEmpty else { return }
        Task {
            await model.login(login, password: password)
            if model.mode != .needsLogin { password = "" }
        }
    }
}

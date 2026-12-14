import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var confirmLogout = false

    var body: some View {
        @Bindable var model = model
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                AppHeader("Period", subtitle: "Plan lekcji i zastępstwa z Librusa w pasku menu")
                    .padding(.bottom, Theme.Spacing.xs)

                VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                    PanelHeader("Konto", symbol: "person.crop.circle") {
                        if model.mode != .needsLogin {
                            Button(model.mode == .demo ? "Wyjdź z trybu demo" : "Wyloguj") { confirmLogout = true }
                                .buttonStyle(.subtle)
                        }
                    }
                    Group {
                        switch model.mode {
                        case let .librus(login):
                            Text("Zalogowano do Librusa jako **\(login)**")
                        case .demo:
                            Text("Tryb demo — przykładowy plan")
                        case .needsLogin:
                            Text("Nie zalogowano")
                        }
                    }
                    .foregroundStyle(Theme.Colors.textPrimary)
                    if case .librus = model.mode {
                        Hairline()
                        ToggleRow("Zapamiętaj hasło i loguj automatycznie", isOn: Binding(
                            get: { model.rememberPassword },
                            set: { model.setRememberPassword($0) }
                        ))
                        Label(
                            model.isPasswordStored
                                ? "Hasło jest w Pęku kluczy — Period zaloguje się sam po każdym uruchomieniu."
                                : "Hasło nie jest zapisane — po zamknięciu Period trzeba będzie zalogować się ponownie.",
                            systemImage: model.isPasswordStored ? "key.fill" : "key.slash"
                        )
                        .font(.caption)
                        .foregroundStyle(Theme.Colors.textSecondary)
                    }
                }
                .card()

                VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                    PanelHeader("Pasek menu", symbol: "menubar.rectangle")
                    ToggleRow("Pokazuj odliczanie do końca lekcji / przerwy", isOn: $model.showCountdown)
                    Hairline()
                    ToggleRow("Pokazuj odliczanie (weekend, święta, ferie, wakacje)", isOn: $model.showCountdowns)
                    Hairline()
                    ControlRow("Ferie zimowe od:",
                               subtitle: "Termin ferii zależy od województwa — sprawdź go na stronie kuratorium lub szkoły.") {
                        HStack(spacing: Theme.Spacing.s) {
                            if model.winterBreakStart != nil {
                                DatePicker("", selection: Binding(
                                    get: { model.winterBreakStart ?? Date() },
                                    set: { model.winterBreakStart = $0 }
                                ), displayedComponents: .date)
                                .labelsHidden()
                            }
                            Toggle(isOn: Binding(
                                get: { model.winterBreakStart != nil },
                                set: { model.winterBreakStart = $0 ? (model.winterBreakStart ?? Date()) : nil }
                            )) { Text("Ferie zimowe od:") }
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                        }
                    }
                    Hairline()
                    ToggleRow("Uruchamiaj Period po zalogowaniu", isOn: Binding(
                        get: { model.launchAtLogin },
                        set: { model.setLaunchAtLogin($0) }
                    ))
                }
                .card()

                VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                    PanelHeader("Powiadomienia", symbol: "bell.badge")
                    ToggleRow("Powiadamiaj o nowych zastępstwach i odwołanych lekcjach", isOn: Binding(
                        get: { model.notifyChanges },
                        set: { model.setNotifyChanges($0) }
                    ))
                    Hairline()
                    ToggleRow("Powiadamiaj o nowych sprawdzianach, ogłoszeniach i wiadomościach", isOn: Binding(
                        get: { model.notifySchoolNews },
                        set: { model.setNotifySchoolNews($0) }
                    ))
                    Hairline()
                    ControlRow("Przypomnienie przed lekcją") {
                        Picker("Przypomnienie przed lekcją", selection: $model.reminderMinutes) {
                            Text("Wyłączone").tag(0)
                            Text("1 min").tag(1)
                            Text("3 min").tag(3)
                            Text("5 min").tag(5)
                            Text("10 min").tag(10)
                        }
                        .labelsHidden()
                        .fixedSize()
                    }
                    Hairline()
                    ControlRow("Wieczorem przypominaj o jutrzejszych sprawdzianach") {
                        Picker("Wieczorem przypominaj o jutrzejszych sprawdzianach", selection: Binding(
                            get: { model.eveningReminderHour ?? -1 },
                            set: { model.eveningReminderHour = $0 >= 0 ? $0 : nil }
                        )) {
                            Text("Wyłączone").tag(-1)
                            ForEach([17, 18, 19, 20, 21], id: \.self) { Text("o \($0):00").tag($0) }
                        }
                        .labelsHidden()
                        .fixedSize()
                    }
                    Text("Plan, terminarz i wiadomości odświeżają się co 30 minut i po wybudzeniu Maca. Ostatnio pobrane dane działają też bez internetu. Notatkę do lekcji dodasz prawym przyciskiem na lekcji w planie.")
                        .font(.caption)
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .card()

                VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                    PanelHeader("Aktualizacje", symbol: "arrow.down.circle")
                    UpdateSettingsSection(checker: model.updates)
                }
                .card()

                Text("Period nie jest powiązany z Librusem ani Synergią. Korzysta z nieoficjalnego API, bez telemetrii. Dane logowania, plan i wiadomości trafiają tylko do serwerów Librusa; poza tym aplikacja łączy się wyłącznie z GitHubem, żeby sprawdzić aktualizacje (można wyłączyć).")
                    .font(.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(Theme.Spacing.xl)
        }
        .frame(width: 540, height: 760)
        .background(AuroraBackground())
        .tint(Theme.Colors.accent)
        .alert(model.mode == .demo ? "Wyjść z trybu demo?" : "Wylogować z Librusa?", isPresented: $confirmLogout) {
            Button(model.mode == .demo ? "Wyjdź" : "Wyloguj", role: .destructive) { model.logout() }
            Button("Anuluj", role: .cancel) {}
        } message: {
            Text("Zapisane hasło i pobrany plan zostaną usunięte z tego Maca.")
        }
    }
}

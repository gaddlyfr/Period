import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var confirmLogout = false

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: Theme.Spacing.l) {
            HStack(spacing: Theme.Spacing.s) {
                Image(systemName: "bell.fill")
                    .font(.largeTitle.weight(.semibold))
                    .foregroundStyle(Theme.accentGradient)
                VStack(alignment: .leading) {
                    Text("Period").font(.largeTitle.weight(.bold)).foregroundStyle(Theme.Colors.textPrimary)
                    Text("Plan lekcji i zastępstwa z Librusa w pasku menu").foregroundStyle(Theme.Colors.textSecondary)
                }
            }

            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                Label("Konto", systemImage: "person.crop.circle").font(.headline)
                HStack {
                    switch model.mode {
                    case let .librus(login):
                        Text("Zalogowano do Librusa jako **\(login)**")
                    case .demo:
                        Text("Tryb demo — przykładowy plan")
                    case .needsLogin:
                        Text("Nie zalogowano")
                    }
                    Spacer()
                    if model.mode != .needsLogin {
                        Button(model.mode == .demo ? "Wyjdź z trybu demo" : "Wyloguj") { confirmLogout = true }
                    }
                }
                .foregroundStyle(Theme.Colors.textPrimary)
                if case .librus = model.mode {
                    Toggle("Zapamiętaj hasło i loguj automatycznie", isOn: Binding(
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
                Label("Pasek menu i powiadomienia", systemImage: "bell.badge").font(.headline)
                Toggle("Pokazuj odliczanie do końca lekcji / przerwy", isOn: $model.showCountdown)
                Toggle("Powiadamiaj o nowych zastępstwach i odwołanych lekcjach", isOn: Binding(
                    get: { model.notifyChanges },
                    set: { model.setNotifyChanges($0) }
                ))
                Picker("Przypomnienie przed lekcją", selection: $model.reminderMinutes) {
                    Text("Wyłączone").tag(0)
                    Text("1 min").tag(1)
                    Text("3 min").tag(3)
                    Text("5 min").tag(5)
                    Text("10 min").tag(10)
                }
                Toggle("Powiadamiaj o nowych sprawdzianach, ogłoszeniach i wiadomościach", isOn: Binding(
                    get: { model.notifySchoolNews },
                    set: { model.setNotifySchoolNews($0) }
                ))
                Picker("Wieczorem przypominaj o jutrzejszych sprawdzianach", selection: Binding(
                    get: { model.eveningReminderHour ?? -1 },
                    set: { model.eveningReminderHour = $0 >= 0 ? $0 : nil }
                )) {
                    Text("Wyłączone").tag(-1)
                    ForEach([17, 18, 19, 20, 21], id: \.self) { Text("o \($0):00").tag($0) }
                }
                Toggle("Pokazuj odliczanie (weekend, święta, ferie, wakacje)", isOn: $model.showCountdowns)
                HStack {
                    Toggle("Ferie zimowe od:", isOn: Binding(
                        get: { model.winterBreakStart != nil },
                        set: { model.winterBreakStart = $0 ? (model.winterBreakStart ?? Date()) : nil }
                    ))
                    if model.winterBreakStart != nil {
                        DatePicker("", selection: Binding(
                            get: { model.winterBreakStart ?? Date() },
                            set: { model.winterBreakStart = $0 }
                        ), displayedComponents: .date)
                        .labelsHidden()
                    }
                }
                Text("Termin ferii zależy od województwa — sprawdź go na stronie kuratorium lub szkoły.")
                    .font(.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
                Toggle("Uruchamiaj Period po zalogowaniu", isOn: Binding(
                    get: { model.launchAtLogin },
                    set: { model.setLaunchAtLogin($0) }
                ))
                Text("Plan, terminarz i wiadomości odświeżają się co 30 minut i po wybudzeniu Maca. Ostatnio pobrane dane działają też bez internetu. Notatkę do lekcji dodasz prawym przyciskiem na lekcji w planie.")
                    .font(.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
            .card()

            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                Label("Aktualizacje", systemImage: "arrow.down.circle").font(.headline)
                UpdateSettingsSection(checker: model.updates)
            }
            .card()

            Text("Period nie jest powiązany z Librusem ani Synergią. Korzysta z nieoficjalnego API, bez telemetrii. Dane logowania, plan i wiadomości trafiają tylko do serwerów Librusa; poza tym aplikacja łączy się wyłącznie z GitHubem, żeby sprawdzić aktualizacje (można wyłączyć).")
                .font(.caption)
                .foregroundStyle(Theme.Colors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Theme.Spacing.xl)
        .frame(width: 520)
        .background(Theme.Colors.background)
        .tint(Theme.Colors.accent)
        .alert(model.mode == .demo ? "Wyjść z trybu demo?" : "Wylogować z Librusa?", isPresented: $confirmLogout) {
            Button(model.mode == .demo ? "Wyjdź" : "Wyloguj", role: .destructive) { model.logout() }
            Button("Anuluj", role: .cancel) {}
        } message: {
            Text("Zapisane hasło i pobrany plan zostaną usunięte z tego Maca.")
        }
    }
}

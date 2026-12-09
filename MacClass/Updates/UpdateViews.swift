import SwiftUI

/// Baner „Dostępna nowa wersja” — pokazywany tylko, gdy jest aktualizacja.
struct UpdateBanner: View {
    let checker: UpdateChecker

    var body: some View {
        if checker.updateAvailable {
            HStack(spacing: Theme.Spacing.s) {
                Image(systemName: "arrow.down.circle.fill")
                    .foregroundStyle(Theme.accentGradient)
                Text("Dostępna wersja \(checker.latestVersionText)")
                    .font(.callout.weight(.medium))
                    .foregroundStyle(Theme.Colors.textPrimary)
                Spacer()
                Button("Pobierz") { checker.openReleasePage() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
            }
            .padding(Theme.Spacing.m)
            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.Colors.accent.opacity(0.15)))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.Colors.accent.opacity(0.4)))
        }
    }
}

/// Sekcja ustawień: automatyczne sprawdzanie i przycisk „Sprawdź teraz”.
struct UpdateSettingsSection: View {
    @Bindable var checker: UpdateChecker

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Toggle("Sprawdzaj aktualizacje automatycznie (raz dziennie)", isOn: $checker.automaticChecks)
            HStack {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
                Spacer()
                if checker.isChecking {
                    ProgressView().controlSize(.small)
                }
                if checker.updateAvailable {
                    Button("Pobierz \(checker.latestVersionText)") { checker.openReleasePage() }
                }
                Button("Sprawdź teraz") { Task { await checker.checkNow() } }
                    .disabled(checker.isChecking)
            }
            Text("Sprawdzanie łączy się tylko z publicznym API GitHuba; nic nie jest pobierane ani instalowane samo.")
                .font(.caption2)
                .foregroundStyle(Theme.Colors.textSecondary)
        }
    }

    private var status: String {
        if let error = checker.lastError { return error }
        if checker.updateAvailable { return String(localized: "Dostępna nowa wersja: \(checker.latestVersionText) (masz \(checker.currentVersion)).") }
        if checker.latest != nil { return String(localized: "Masz najnowszą wersję (\(checker.currentVersion)).") }
        return String(localized: "Wersja \(checker.currentVersion)")
    }
}

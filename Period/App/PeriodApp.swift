import SwiftUI

@main
struct PeriodApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = AppModel()

    var body: some Scene {
        MenuBarExtra {
            PopoverView()
                .environment(model)
                .preferredColorScheme(.dark)
        } label: {
            MenuBarLabel(model: model)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView()
                .environment(model)
                .preferredColorScheme(.dark)
        }
        .windowResizability(.contentSize)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.appearance = NSAppearance(named: .darkAqua)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if !AppModel.isRunningTests { MoveToApplications.offerIfNeeded() }
    }
}

/// Ikona i odliczanie w pasku menu.
struct MenuBarLabel: View {
    let model: AppModel

    var body: some View {
        let title = model.menuTitle
        HStack(spacing: 4) {
            Image(systemName: symbol)
            if !title.isEmpty {
                Text(title).monospacedDigit()
            }
        }
        .accessibilityLabel(Text(title.isEmpty ? "Period" : title))
    }

    private var symbol: String {
        if case .lesson = model.status { return "bell.and.waves.left.and.right.fill" }
        if model.lessons.contains(where: { $0.hasChange && $0.end > model.now && $0.dayKey == SchoolCalendar.dayKey(model.now) }) {
            return "bell.badge.fill"
        }
        return "bell.fill"
    }
}

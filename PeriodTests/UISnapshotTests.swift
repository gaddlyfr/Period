import AppKit
import SwiftUI
import XCTest
@testable import Period

/// Zrzuty ekranów interfejsu do PNG — do przeglądania wyglądu bez klikania po aplikacji.
/// Uruchamiane tylko na żądanie: `TEST_RUNNER_UI_SNAPSHOT_DIR=/ścieżka xcodebuild test -only-testing:PeriodTests/UISnapshotTests`.
@MainActor
final class UISnapshotTests: XCTestCase {
    func testSnapshots() async throws {
        guard let dir = ProcessInfo.processInfo.environment["UI_SNAPSHOT_DIR"] else {
            throw XCTSkip("Ustaw TEST_RUNNER_UI_SNAPSHOT_DIR, żeby zrobić zrzuty.")
        }
        let folder = FileManager.default.temporaryDirectory.appending(path: "period-snapshots-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let defaults = UserDefaults(suiteName: "period.snapshots.\(UUID().uuidString)")!
        func makeModel() -> AppModel {
            AppModel(keychain: KeychainStore(service: "com.local.tests.snapshots.\(UUID().uuidString)"),
                     cache: TimetableCache(directory: folder), defaults: defaults,
                     schoolCache: SchoolDataCache(directory: folder), notesStore: NotesStore(directory: folder))
        }

        // Zakładka okienka jest w @AppStorage (UserDefaults.standard) — przywracamy ją po zrzutach.
        let savedTab = UserDefaults.standard.object(forKey: "popoverTab")
        defer { UserDefaults.standard.set(savedTab, forKey: "popoverTab") }

        let login = makeModel()
        try Snapshot.render(PopoverView().environment(login), width: 430, to: dir, name: "period-login")

        let model = makeModel()
        model.enableDemo()
        try await Task.sleep(for: .milliseconds(200))
        await model.refresh()
        if let day = model.availableDays.first(where: { $0 >= SchoolCalendar.dayKey(Date()) }) ?? model.availableDays.first {
            model.selectedDayKey = day
        }
        for tab in PopoverTab.allCases {
            UserDefaults.standard.set(tab.rawValue, forKey: "popoverTab")
            try Snapshot.render(PopoverView().environment(model), width: 430, to: dir, name: "period-\(tab.rawValue)")
        }
        try Snapshot.render(SettingsView().environment(model), width: 540, height: 1500, to: dir, name: "period-settings")
    }
}

/// Renderuje widok SwiftUI w ukrytym oknie (ciemny wygląd) i zapisuje PNG w skali 2×.
@MainActor
enum Snapshot {
    static func render<V: View>(_ view: V, width: CGFloat, height: CGFloat? = nil, to dir: String, name: String) throws {
        let language = ProcessInfo.processInfo.environment["UI_SNAPSHOT_LANGUAGE"]
        let root = view.environment(\.locale, language.map { Locale(identifier: $0) } ?? .current)
            .environment(\.colorScheme, .dark).preferredColorScheme(.dark)
        let host = NSHostingView(rootView: root)
        host.appearance = NSAppearance(named: .darkAqua)
        host.frame = CGRect(x: 0, y: 0, width: width, height: height ?? 100)
        if height == nil {
            host.layoutSubtreeIfNeeded()
            host.frame.size.height = max(100, host.fittingSize.height)
        }
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = .black
        window.contentView = host
        window.setFrameOrigin(NSPoint(x: -10000, y: -10000))
        window.orderFront(nil)
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        let scale: CGFloat = 2
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(host.bounds.width * scale), pixelsHigh: Int(host.bounds.height * scale),
                                   bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = host.bounds.size
        host.cacheDisplay(in: host.bounds, to: rep)
        window.orderOut(nil)
        let url = URL(fileURLWithPath: dir).appending(path: name + ".png")
        try rep.representation(using: .png, properties: [:])!.write(to: url)
    }
}

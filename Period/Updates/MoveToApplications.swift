import AppKit

enum MoveToApplications {
    static func needsMove(_ bundle: URL, downloads: URL, readOnly: Bool) -> Bool {
        let path = bundle.standardizedFileURL.path
        return readOnly || path.contains("/AppTranslocation/")
            || path.hasPrefix(downloads.standardizedFileURL.path + "/")
    }

    @MainActor private(set) static var isOffering = false

    @MainActor
    static func offerIfNeeded() {
        let bundle = Bundle.main.bundleURL
        let fm = FileManager.default
        guard let downloads = fm.urls(for: .downloadsDirectory, in: .userDomainMask).first else { return }
        let readOnly = (try? bundle.resourceValues(forKeys: [.volumeIsReadOnlyKey]).volumeIsReadOnly) ?? false
        let defaults = UserDefaults.standard
        let preference = "moveToApplicationsDeclined"
        guard needsMove(bundle, downloads: downloads, readOnly: readOnly), !defaults.bool(forKey: preference) else { return }
        isOffering = true
        defer { isOffering = false }

        let alert = NSAlert()
        alert.messageText = String(localized: "Przenieść Period do Aplikacji?")
        alert.informativeText = String(localized: "Aplikacja uruchomi się ponownie z folderu Aplikacje. Jeśli jest już tam zainstalowana, otworzy się istniejąca kopia.")
        alert.addButton(withTitle: String(localized: "Przenieś do Aplikacji"))
        alert.addButton(withTitle: String(localized: "Nie teraz"))
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = String(localized: "Nie pytaj więcej")
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn else {
            if alert.suppressionButton?.state == .on { defaults.set(true, forKey: preference) }
            return
        }

        do {
            let target = UpdateInstaller.applicationsTarget(named: "Period.app")
            if !fm.fileExists(atPath: target.path) {
                try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                let stage = target.deletingLastPathComponent().appending(path: ".move-\(UUID().uuidString).app")
                defer { try? fm.removeItem(at: stage) }
                try fm.copyItem(at: bundle, to: stage)
                _ = try? UpdateInstaller.run("/usr/bin/xattr", ["-dr", "com.apple.quarantine", stage.path])
                try fm.moveItem(at: stage, to: target)
            }
            guard let identifier = Bundle.main.bundleIdentifier,
                  Bundle(url: target)?.bundleIdentifier == identifier else {
                throw UpdateInstaller.InstallError.wrongBundle(target.lastPathComponent)
            }
            UpdateInstaller.relaunch(target)
        } catch {
            let failure = NSAlert(error: error)
            failure.messageText = String(localized: "Nie udało się przenieść aplikacji")
            failure.runModal()
        }
    }
}

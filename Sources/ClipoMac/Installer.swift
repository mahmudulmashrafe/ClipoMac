import AppKit
import ServiceManagement

enum AppLocation: String, CaseIterable, Identifiable {
    case system, user
    var id: String { rawValue }

    var folder: URL {
        switch self {
        case .system:
            return URL(fileURLWithPath: "/Applications", isDirectory: true)
        case .user:
            return FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Applications", isDirectory: true)
        }
    }

    var title: String {
        switch self {
        case .system: return "Applications folder"
        case .user: return "Applications in your home folder"
        }
    }

    var subtitle: String {
        switch self {
        case .system: return "/Applications · for everyone on this Mac"
        case .user: return "~/Applications · only for you"
        }
    }
}

/// Copies the app into Applications and finishes setup work after relaunch.
enum Installer {
    static var currentURL: URL { Bundle.main.bundleURL.resolvingSymlinksInPath() }

    static var currentLocation: AppLocation? {
        let parent = currentURL.deletingLastPathComponent().standardizedFileURL.path
        return AppLocation.allCases.first { $0.folder.standardizedFileURL.path == parent }
    }

    static var isInApplications: Bool { currentLocation != nil }

    /// Setup runs on first launch, and whenever the app is opened from outside
    /// Applications (for example straight from the .dmg).
    static var needsSetup: Bool {
        !UserDefaults.standard.bool(forKey: Prefs.setupDone) || !isInApplications
    }

    static var existingInstall: URL? {
        AppLocation.allCases
            .flatMap { [$0.folder.appendingPathComponent("ClipoMac.app"),
                        $0.folder.appendingPathComponent("ClipVault.app")] }
            .first { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// Quits the old ClipVault app (this app's earlier name) and moves it to the Trash.
    static func retireLegacyApp() async {
        let old = NSRunningApplication.runningApplications(withBundleIdentifier: Prefs.legacyBundleID)
        old.forEach { $0.terminate() }
        for _ in 0..<30 where old.contains(where: { !$0.isTerminated }) {
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        for location in AppLocation.allCases {
            let url = location.folder.appendingPathComponent("ClipVault.app")
            if FileManager.default.fileExists(atPath: url.path) {
                try? FileManager.default.trashItem(at: url, resultingItemURL: nil)
            }
        }
    }

    static var systemFolderWritable: Bool {
        FileManager.default.isWritableFile(atPath: AppLocation.system.folder.path)
    }

    /// The mounted disk image this copy is running from, if any.
    static var mountedVolume: String? {
        let parts = currentURL.pathComponents   // ["/", "Volumes", "ClipoMac", "Install ClipoMac.app"]
        guard parts.count > 2, parts[1] == "Volumes" else { return nil }
        return "/Volumes/" + parts[2]
    }

    static func install(to location: AppLocation) async throws -> URL {
        let fm = FileManager.default
        let destination = location.folder.appendingPathComponent("ClipoMac.app")
        if destination.standardizedFileURL.path == currentURL.standardizedFileURL.path {
            return destination   // already running from the right place
        }

        try fm.createDirectory(at: location.folder, withIntermediateDirectories: true)
        await retireLegacyApp()

        // Quit an older copy that may be running, so it can be replaced.
        let me = NSRunningApplication.current.processIdentifier
        let others = NSRunningApplication
            .runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
            .filter { $0.processIdentifier != me }
        others.forEach { $0.terminate() }
        for _ in 0..<30 where others.contains(where: { !$0.isTerminated }) {
            try await Task.sleep(nanoseconds: 100_000_000)
        }

        // The old version goes to the Trash rather than being deleted outright.
        if fm.fileExists(atPath: destination.path) {
            try fm.trashItem(at: destination, resultingItemURL: nil)
        }
        try fm.copyItem(at: currentURL, to: destination)
        clearQuarantine(at: destination)
        return destination
    }

    /// Clears the inherited download quarantine flag from the installed copy so
    /// Gatekeeper does not prompt a second time after the user already approved
    /// "Install ClipoMac".
    private static func clearQuarantine(at url: URL) {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
        task.arguments = ["-dr", "com.apple.quarantine", url.path]
        task.standardOutput = FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        try? task.run()
        task.waitUntilExit()
    }

    static func describe(_ error: Error) -> String {
        let ns = error as NSError
        if ns.domain == NSCocoaErrorDomain,
           [NSFileWriteNoPermissionError, NSFileReadNoPermissionError].contains(ns.code) {
            return "You don't have permission to install there. Go back and choose \"Applications in your home folder\"."
        }
        return ns.localizedDescription
    }

    /// Work the freshly installed copy does on its first launch.
    static func finishPendingTasks() {
        let d = UserDefaults.standard

        if d.bool(forKey: Prefs.pendingLoginItem) {
            try? SMAppService.mainApp.register()
            d.removeObject(forKey: Prefs.pendingLoginItem)
        }

        if let volume = d.string(forKey: Prefs.ejectVolumePath) {
            d.removeObject(forKey: Prefs.ejectVolumePath)
            guard volume.hasPrefix("/Volumes/"),
                  !currentURL.path.hasPrefix(volume + "/") else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                let eject = Process()
                eject.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
                eject.arguments = ["detach", volume, "-quiet"]
                try? eject.run()
            }
        }
    }
}

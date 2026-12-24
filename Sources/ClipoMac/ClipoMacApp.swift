import AppKit

/// Plain AppKit entry point. (A SwiftUI `App` with only a Settings scene makes
/// macOS show an empty Settings window whenever the app is launched again,
/// for example right after installing. This avoids that.)
@main
enum ClipoMacMain {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)   // menu bar only, never in the Dock
        app.mainMenu = makeMainMenu()
        withExtendedLifetime(delegate) { app.run() }
    }

    /// Hidden menu so ⌘C, ⌘V, ⌘A and ⌘Z work in the search field.
    @MainActor
    private static func makeMainMenu() -> NSMenu {
        let main = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Quit ClipoMac", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)

        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        main.addItem(editItem)
        return main
    }
}

enum AppInfo {
    static let name = "ClipoMac"
    static let developer = "Mahmudul Mashrafe"
    static let tagline = "Encrypted clipboard history for your Mac"
    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    }
}

enum Prefs {
    static let paused = "paused"
    static let captureImages = "captureImages"
    static let ignoreSensitive = "ignoreSensitive"
    static let autoPaste = "autoPaste"
    static let retentionDays = "retentionDays"
    static let vaultPath = "vaultPath"
    static let transparency = "transparency"
    static let hideFromCapture = "hideFromCapture"

    // How many unpinned clips of each type to keep; older ones are deleted.
    static let maxText = "maxText"
    static let maxImages = "maxImages"
    static let maxFiles = "maxFiles"

    // Setup assistant
    static let setupDone = "setupDone"
    static let pendingLoginItem = "pendingLoginItem"
    static let justInstalled = "justInstalled"
    static let ejectVolumePath = "ejectVolumePath"

    private static let migratedV2 = "prefsMigratedV2"
    private static let importedLegacy = "importedFromClipVault"

    /// The app used to be called ClipVault (bundle id com.clipvault.app).
    static let legacyBundleID = "com.clipvault.app"

    static func registerDefaults() {
        let d = UserDefaults.standard
        importLegacySettings(into: d)
        d.register(defaults: [
            paused: false,
            captureImages: true,
            ignoreSensitive: true,
            autoPaste: false,
            retentionDays: 0,
            transparency: 0.0,
            hideFromCapture: true,
            maxText: 200,
            maxImages: 50,
            maxFiles: 100,
            setupDone: false
        ])

        // One-time update for existing installs: transparency back to 0%,
        // and the old single "keep up to" value becomes the text limit.
        if !d.bool(forKey: migratedV2) {
            d.set(0.0, forKey: transparency)
            let old = d.integer(forKey: "maxItems")
            if old > 0 { d.set(old, forKey: maxText) }
            d.removeObject(forKey: "maxItems")
            d.set(true, forKey: migratedV2)
        }
    }

    /// One-time copy of settings from the old ClipVault app, so the rename
    /// keeps your vault folder, limits and preferences.
    private static func importLegacySettings(into d: UserDefaults) {
        guard !d.bool(forKey: importedLegacy) else { return }
        defer { d.set(true, forKey: importedLegacy) }

        let keys = [paused, captureImages, ignoreSensitive, autoPaste, retentionDays, vaultPath,
                    transparency, maxText, maxImages, maxFiles, setupDone, migratedV2, "maxItems"]
        if let old = d.persistentDomain(forName: legacyBundleID) {
            for key in keys where d.object(forKey: key) == nil {
                if let value = old[key] { d.set(value, forKey: key) }
            }
        }

        // History saved by ClipVault in its default folder stays where it is.
        if d.string(forKey: vaultPath) == nil {
            let oldFolder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("ClipVault", isDirectory: true)
            if FileManager.default.fileExists(atPath: oldFolder.appendingPathComponent("history.vault").path) {
                d.set(oldFolder.path, forKey: vaultPath)
            }
        }
    }
}

import AppKit

/// Decides where the encrypted vault lives. On first launch the user is asked.
enum StorageLocation {
    static var defaultFolder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ClipoMac", isDirectory: true)
    }

    static var saved: URL? {
        guard let path = UserDefaults.standard.string(forKey: Prefs.vaultPath), !path.isEmpty else { return nil }
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    static func save(_ url: URL) {
        UserDefaults.standard.set(url.path, forKey: Prefs.vaultPath)
    }

    /// The vault folder used to be called "ClipVault" (the app's earlier name).
    /// Renames it to "ClipoMac" in the same place. Only the folder's name changes;
    /// the encrypted files inside are untouched, so nothing needs re-encrypting.
    static func renameLegacyFolderIfNeeded() {
        guard let current = saved, current.lastPathComponent == "ClipVault" else { return }
        let fm = FileManager.default
        let target = current.deletingLastPathComponent().appendingPathComponent("ClipoMac", isDirectory: true)
        guard fm.fileExists(atPath: current.path) else {
            save(target)   // old folder is gone; use the new name from now on
            return
        }

        // A "ClipoMac" folder may already exist there with nothing of value in it
        // (just the readme). Clear that out of the way; never touch real data.
        if fm.fileExists(atPath: target.path) {
            let contents = (try? fm.contentsOfDirectory(atPath: target.path)) ?? []
            let onlyReadme = contents.allSatisfy { $0 == "About this folder.txt" || $0 == ".DS_Store" }
            guard onlyReadme else { return }   // keep using the old folder rather than risk anything
            try? fm.removeItem(at: target)
        }

        do {
            try fm.moveItem(at: current, to: target)
            save(target)
        } catch {
            // If the rename isn't possible (e.g. a read-only drive), keep using the old folder.
        }
    }

    static func display(_ url: URL) -> String {
        (url.path as NSString).abbreviatingWithTildeInPath
    }

    /// Returns the vault folder, asking the user on first launch.
    @MainActor
    static func resolveOnLaunch() -> URL {
        if let saved { return saved }

        // Someone upgrading from the first version already has data in the default place.
        if FileManager.default.fileExists(atPath: defaultFolder.appendingPathComponent("history.vault").path) {
            save(defaultFolder)
            return defaultFolder
        }

        let chosen = askOnFirstLaunch()
        save(chosen)
        return chosen
    }

    @MainActor
    private static func askOnFirstLaunch() -> URL {
        NSApp.activate(ignoringOtherApps: true)
        while true {
            let alert = NSAlert()
            alert.messageText = "Welcome to ClipoMac"
            alert.informativeText = """
            Where should ClipoMac keep your clipboard history?

            Everything is saved encrypted (AES-256), and the key stays in your Keychain. \
            You can change this later in Settings.

            Default: \(display(defaultFolder))
            """
            alert.addButton(withTitle: "Use Default")
            alert.addButton(withTitle: "Choose Folder…")

            if alert.runModal() == .alertSecondButtonReturn {
                if let picked = pickFolder() { return picked }
                continue // cancelled the folder picker, ask again
            }
            return defaultFolder
        }
    }

    /// Shows a folder picker. Returns `<picked>/ClipoMac`.
    @MainActor
    static func pickFolder() -> URL? {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.title = "Choose where ClipoMac stores your history"
        panel.message = "A \"ClipoMac\" folder will be created inside the folder you pick."
        panel.prompt = "Use This Folder"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        return url.lastPathComponent == "ClipoMac"
            ? url
            : url.appendingPathComponent("ClipoMac", isDirectory: true)
    }
}

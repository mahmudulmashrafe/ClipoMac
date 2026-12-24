import AppKit
import SwiftUI
import Carbon.HIToolbox
import ServiceManagement
import QuartzCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private var panel: ClipPanel?
    private var store: ClipStore?
    private var hotKey: HotKey?
    private var keyMonitor: Any?
    private var clickOutsideMonitor: Any?
    private var lastClosed = Date.distantPast
    private var isClosing = false
    private var setup: SetupWindowController?

    // MARK: - Launch

    func applicationDidFinishLaunching(_ notification: Notification) {
        Prefs.registerDefaults()
        StorageLocation.renameLegacyFolderIfNeeded()

        if Installer.needsSetup {
            // Stay a menu-bar-only app even during setup, so no Dock icon ever appears.
            NSApp.setActivationPolicy(.accessory)
            let controller = SetupWindowController { [weak self] in
                // Called when setup finished in this same copy (already in Applications).
                self?.setup = nil
                self?.startMenuBarApp()
            }
            setup = controller
            controller.show()
            return
        }
        startMenuBarApp()
    }

    private func startMenuBarApp() {
        NSApp.setActivationPolicy(.accessory)   // menu bar only, no Dock icon
        Installer.finishPendingTasks()

        let store = ClipStore(folder: StorageLocation.resolveOnLaunch())
        self.store = store

        // Compact status item: just the paperclip, no extra padding.
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.autosaveName = "ClipoMacStatusItem"   // remembers position after ⌘-drag
        if let button = item.button {
            let image = NSImage(named: "MenuBarIcon")
                ?? NSImage(systemSymbolName: "paperclip", accessibilityDescription: "ClipoMac")
            image?.size = NSSize(width: 18, height: 18)
            image?.isTemplate = true
            button.image = image
            button.imagePosition = .imageOnly
            button.toolTip = "ClipoMac (⇧⌘V)"
            button.target = self
            button.action = #selector(statusItemClicked)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        statusItem = item

        panel = ClipPanel(rootView:
            ContentView(onPick: { [weak self] clip in self?.pick(clip) },
                        onClose: { [weak self] in self?.closePanel(animated: true) })
                .environmentObject(store)
        )

        NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification,
                                               object: panel, queue: .main) { [weak self] _ in
            Task { @MainActor in
                // Close when focus moves elsewhere, but not while a folder picker or alert is up.
                if NSApp.modalWindow == nil { self?.closePanel() }
            }
        }

        // ⇧⌘V opens the history from anywhere.
        hotKey = HotKey(keyCode: UInt32(kVK_ANSI_V), modifiers: UInt32(cmdKey | shiftKey)) { [weak self] in
            self?.togglePanel()
        }

        installKeyMonitor()
        updateIcon()
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.updateIcon()
                self?.panel?.applyTransparency()
                self?.panel?.applyPrivacy()
            }
        }

        if UserDefaults.standard.bool(forKey: Prefs.justInstalled) {
            UserDefaults.standard.set(false, forKey: Prefs.justInstalled)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.openPanel() }
        }
    }

    /// Shows a soft rounded background behind the paperclip while the panel is open,
    /// like the system icons (Wi-Fi, Control Center) do when their menus are open.
    private func setIconHighlighted(_ on: Bool) {
        guard let button = statusItem?.button else { return }
        button.wantsLayer = true
        guard let layer = button.layer else { return }
        if on {
            var color = NSColor.clear.cgColor
            button.effectiveAppearance.performAsCurrentDrawingAppearance {
                color = NSColor.labelColor.withAlphaComponent(0.18).cgColor
            }
            layer.cornerRadius = 5
            layer.backgroundColor = color
        } else {
            layer.backgroundColor = NSColor.clear.cgColor
        }
        button.highlight(on)
    }

    private func updateIcon() {
        statusItem?.button?.appearsDisabled = UserDefaults.standard.bool(forKey: Prefs.paused)
    }

    // MARK: - Panel

    @objc private func statusItemClicked() {
        if NSApp.currentEvent?.type == .rightMouseUp {
            showQuickMenu()
        } else {
            togglePanel()
        }
    }

    /// Double-clicking ClipoMac in Finder or Launchpad while it's running opens the history.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if setup == nil { openPanel() }
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        store?.flush()
    }

    private func togglePanel() {
        guard let panel else { return }
        if panel.isVisible && !isClosing {
            closePanel()
        } else if Date().timeIntervalSince(lastClosed) > 0.25 {
            // The debounce stops a click on the icon from closing and instantly reopening it.
            openPanel()
        }
    }

    private func openPanel() {
        guard let panel, let store, let button = statusItem?.button else { return }
        store.resetForOpen()
        isClosing = false
        guard let target = panel.targetFrame(below: button) else { return }
        panel.applyTransparency()

        // Unfold out of the icon: start as a small tab under the paperclip,
        // then grow to the right and down.
        panel.setFrame(panel.originFrame(for: target, below: button), display: false)
        panel.alphaValue = 0
        panel.makeKeyAndOrderFront(nil)
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.24
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.16, 1, 0.3, 1)
            panel.animator().setFrame(target, display: true)
            panel.animator().alphaValue = 1
        }, completionHandler: {
            panel.invalidateShadow()
        })
        // Show the background now, and again just after the click ends, because the
        // button resets its own state when the mouse is released.
        setIconHighlighted(true)
        DispatchQueue.main.async { [weak self] in
            guard let self, self.panel?.isVisible == true, !self.isClosing else { return }
            self.setIconHighlighted(true)
        }
        NotificationCenter.default.post(name: .clipVaultDidOpen, object: nil)

        clickOutsideMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in self?.closePanel() }
        }
    }

    private func closePanel(animated: Bool = true) {
        guard let panel, panel.isVisible else { return }
        if !animated {
            // Instant: used before auto-paste so ⌘V goes to your app, not the panel.
            isClosing = false
            panel.orderOut(nil)
            panel.alphaValue = 1
            store?.resetToMainPage()
            lastClosed = Date()
            setIconHighlighted(false)
            if let monitor = clickOutsideMonitor {
                NSEvent.removeMonitor(monitor)
                clickOutsideMonitor = nil
            }
            return
        }
        guard !isClosing else { return }
        isClosing = true
        lastClosed = Date()
        setIconHighlighted(false)
        if let monitor = clickOutsideMonitor {
            NSEvent.removeMonitor(monitor)
            clickOutsideMonitor = nil
        }
        // Fold back into the icon.
        let shrink: NSRect = {
            guard let button = statusItem?.button, let target = panel.targetFrame(below: button) else {
                return panel.frame
            }
            return panel.originFrame(for: target, below: button)
        }()
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.16
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().setFrame(shrink, display: true)
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            Task { @MainActor in
                guard let self, self.isClosing else { return }
                panel.orderOut(nil)
                panel.alphaValue = 1
                self.isClosing = false
                self.store?.resetToMainPage()
            }
        })
    }

    private func showQuickMenu() {
        closePanel()
        let paused = UserDefaults.standard.bool(forKey: Prefs.paused)
        let menu = NSMenu()
        menu.addItem(withTitle: "Open ClipoMac", action: #selector(menuOpen), keyEquivalent: "").target = self
        menu.addItem(withTitle: paused ? "Resume Recording" : "Pause Recording",
                     action: #selector(menuTogglePause), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Settings…", action: #selector(menuSettings), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "About ClipoMac", action: #selector(menuAbout), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Quit ClipoMac", action: #selector(menuQuit), keyEquivalent: "q").target = self

        statusItem?.menu = menu
        statusItem?.button?.performClick(nil)
        statusItem?.menu = nil
    }

    @objc private func menuOpen() { openPanel() }
    @objc private func menuTogglePause() {
        let d = UserDefaults.standard
        d.set(!d.bool(forKey: Prefs.paused), forKey: Prefs.paused)
    }
    @objc private func menuSettings() {
        openPanel()
        store?.showingSettings = true
    }
    @objc private func menuAbout() {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: AppInfo.name,
            .credits: NSAttributedString(string: "Developed by \(AppInfo.developer)\n\(AppInfo.tagline)")
        ])
    }
    @objc private func menuQuit() { NSApp.terminate(nil) }

    // MARK: - Picking

    private func pick(_ item: ClipItem) {
        guard let store else { return }
        store.copyToPasteboard(item)
        closePanel(animated: false)

        // The panel never takes focus away from your app, so ⌘V lands where you were typing.
        guard UserDefaults.standard.bool(forKey: Prefs.autoPaste), AXIsProcessTrusted() else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            Paster.pressCommandV()
        }
    }

    /// Keyboard control while the panel is open.
    private func installKeyMonitor() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let panel = self.panel, panel.isVisible, panel.isKeyWindow,
                  let store = self.store else { return event }
            let cmd = event.modifierFlags.contains(.command)

            if event.keyCode == UInt16(kVK_Escape) {
                if store.showingSettings { store.showingSettings = false } else { self.closePanel() }
                return nil
            }
            guard !store.showingSettings, store.vaultError == nil else { return event }

            switch Int(event.keyCode) {
            case kVK_DownArrow:
                store.moveSelection(1); return nil
            case kVK_UpArrow:
                store.moveSelection(-1); return nil
            case kVK_Return, kVK_ANSI_KeypadEnter:
                if let item = store.selectedItem { self.pick(item) }
                return nil
            case kVK_Delete where cmd:
                if let item = store.selectedItem { store.delete(item) }
                return nil
            case kVK_ANSI_P where cmd:
                if let item = store.selectedItem { store.togglePin(item) }
                return nil
            case kVK_ANSI_Comma where cmd:
                store.showingSettings = true
                return nil
            default:
                if cmd, let chars = event.charactersIgnoringModifiers, let n = Int(chars), (1...9).contains(n) {
                    if let item = store.item(at: n - 1) { self.pick(item) }
                    return nil
                }
                return event
            }
        }
    }
}

enum Paster {
    /// Sends ⌘V to the frontmost app. Needs Accessibility permission.
    static func pressCommandV() {
        let source = CGEventSource(stateID: .combinedSessionState)
        let vKey = CGKeyCode(kVK_ANSI_V)
        let down = CGEvent(keyboardEventSource: source, virtualKey: vKey, keyDown: true)
        let up = CGEvent(keyboardEventSource: source, virtualKey: vKey, keyDown: false)
        down?.flags = .maskCommand
        up?.flags = .maskCommand
        down?.post(tap: .cghidEventTap)
        up?.post(tap: .cghidEventTap)
    }
}

extension Notification.Name {
    static let clipVaultDidOpen = Notification.Name("ClipoMacDidOpen")
}

import SwiftUI
import AppKit
import UniformTypeIdentifiers

// MARK: - Window

@MainActor
final class SetupWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private let model = SetupModel()

    init(onFinishedInPlace: @escaping () -> Void) {
        super.init()
        model.onFinishedInPlace = { [weak self] in
            self?.window?.orderOut(nil)
            self?.window = nil
            onFinishedInPlace()
        }
    }

    func show() {
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: SetupView.size),
                              styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.title = "Install ClipoMac"
        window.contentView = NSHostingView(rootView: SetupView().environmentObject(model))
        window.delegate = self
        window.center()
        self.window = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        if !model.finished { NSApp.terminate(nil) }
    }
}

// MARK: - Model

enum SetupStep: Int, CaseIterable {
    case welcome, options, install, done

    var title: String {
        switch self {
        case .welcome: return "Introduction"
        case .options: return "Location & Options"
        case .install: return "Installation"
        case .done: return "Summary"
        }
    }
}

struct InstallTask: Identifiable {
    enum State { case pending, running, done, failed }
    let id = UUID()
    var title: String
    var state: State = .pending
}

@MainActor
final class SetupModel: ObservableObject {
    @Published private(set) var step: SetupStep = .welcome
    @Published private(set) var goingBack = false
    @Published var appLocation: AppLocation
    @Published var vaultFolder: URL = StorageLocation.saved ?? StorageLocation.defaultFolder
    @Published var launchAtLogin = true
    @Published var captureImages = UserDefaults.standard.bool(forKey: Prefs.captureImages)
    @Published var ignoreSensitive = UserDefaults.standard.bool(forKey: Prefs.ignoreSensitive)
    @Published var tasks: [InstallTask] = []
    @Published var errorMessage: String?
    @Published var installing = false

    let alreadyInApplications: Bool
    let isUpdate: Bool
    let systemWritable: Bool

    var finished = false
    var onFinishedInPlace: (() -> Void)?
    private var installedURL: URL?

    init() {
        alreadyInApplications = Installer.isInApplications
        isUpdate = Installer.existingInstall != nil && !Installer.isInApplications
        systemWritable = Installer.systemFolderWritable
        appLocation = Installer.currentLocation ?? (Installer.systemFolderWritable ? .system : .user)
    }

    var progress: Double {
        guard !tasks.isEmpty else { return 0 }
        let done = Double(tasks.filter { $0.state == .done }.count)
        let running = tasks.contains { $0.state == .running } ? 0.5 : 0
        return (done + running) / Double(tasks.count)
    }

    func go(to newStep: SetupStep) {
        goingBack = newStep.rawValue < step.rawValue
        withAnimation(.spring(response: 0.45, dampingFraction: 0.88)) { step = newStep }
    }

    func canJump(to target: SetupStep) -> Bool {
        target.rawValue < step.rawValue && target != .install && step != .install && step != .done
    }

    func chooseVaultFolder() {
        if let url = StorageLocation.pickFolder() { setVaultFolder(url) }
    }

    func setVaultFolder(_ url: URL) {
        let folder = url.lastPathComponent == "ClipoMac"
            ? url : url.appendingPathComponent("ClipoMac", isDirectory: true)
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { vaultFolder = folder }
    }

    private func setTask(_ index: Int, _ state: InstallTask.State) {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.75)) { tasks[index].state = state }
    }

    func runInstall() async {
        guard !installing else { return }
        installing = true
        errorMessage = nil
        tasks = [
            InstallTask(title: alreadyInApplications
                        ? "Checking ClipoMac in Applications"
                        : "Copying ClipoMac to \(appLocation.title)"),
            InstallTask(title: "Creating the encrypted vault folder"),
            InstallTask(title: "Saving your preferences")
        ]

        var current = 0
        do {
            setTask(0, .running)
            try await Task.sleep(nanoseconds: 500_000_000)
            installedURL = try await Installer.install(to: appLocation)
            setTask(0, .done)

            current = 1
            setTask(1, .running)
            try await Task.sleep(nanoseconds: 450_000_000)
            try FileManager.default.createDirectory(at: vaultFolder, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            setTask(1, .done)

            current = 2
            setTask(2, .running)
            let d = UserDefaults.standard
            StorageLocation.save(vaultFolder)
            d.set(captureImages, forKey: Prefs.captureImages)
            d.set(ignoreSensitive, forKey: Prefs.ignoreSensitive)
            if launchAtLogin { d.set(true, forKey: Prefs.pendingLoginItem) }
            if let volume = Installer.mountedVolume { d.set(volume, forKey: Prefs.ejectVolumePath) }
            d.set(true, forKey: Prefs.setupDone)
            d.set(true, forKey: Prefs.justInstalled)
            try await Task.sleep(nanoseconds: 450_000_000)
            setTask(2, .done)

            try await Task.sleep(nanoseconds: 400_000_000)
            go(to: .done)
        } catch {
            setTask(current, .failed)
            withAnimation { errorMessage = Installer.describe(error) }
        }
        installing = false
    }

    /// Opens the installed copy. If we're already that copy, just start the menu bar app.
    func finish() {
        finished = true
        guard let installed = installedURL,
              installed.standardizedFileURL.path != Installer.currentURL.standardizedFileURL.path else {
            onFinishedInPlace?()
            return
        }
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: installed, configuration: config) { _, error in
            DispatchQueue.main.async {
                if error == nil { NSApp.terminate(nil) }
            }
        }
    }
}

// MARK: - Shell

struct SetupView: View {
    static let size = NSSize(width: 740, height: 520)
    @EnvironmentObject var model: SetupModel

    var body: some View {
        HStack(spacing: 0) {
            SetupSidebar()
                .frame(width: 214)
                .background(VisualEffectBackground(material: .sidebar))
            Rectangle().fill(Color.primary.opacity(0.08)).frame(width: 1)
            VStack(spacing: 0) {
                ZStack(alignment: .topLeading) {
                    stepView
                        .id(model.step)
                        .transition(model.goingBack ? backward : forward)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(.horizontal, 34)
                .padding(.top, 42)
                .clipped()

                Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 1)
                bottomBar
                    .padding(.horizontal, 22)
                    .frame(height: 60)
            }
            .background(VisualEffectBackground(material: .windowBackground))
        }
        .frame(width: Self.size.width, height: Self.size.height)
    }

    private var forward: AnyTransition {
        .asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity),
                    removal: .move(edge: .leading).combined(with: .opacity))
    }

    private var backward: AnyTransition {
        .asymmetric(insertion: .move(edge: .leading).combined(with: .opacity),
                    removal: .move(edge: .trailing).combined(with: .opacity))
    }

    @ViewBuilder
    private var stepView: some View {
        switch model.step {
        case .welcome: WelcomeStep()
        case .options: OptionsStep()
        case .install: InstallStep()
        case .done: DoneStep()
        }
    }

    private var bottomBar: some View {
        HStack(spacing: 10) {
            if model.step == .options || (model.step == .install && model.errorMessage != nil) {
                Button {
                    model.go(to: model.step == .options ? .welcome : .options)
                } label: {
                    Label("Back", systemImage: "chevron.left")
                }
                .controlSize(.large)
                .keyboardShortcut(.cancelAction)
                .transition(.opacity)
            }
            Spacer()
            switch model.step {
            case .welcome:
                primary("Continue", symbol: "arrow.right") { model.go(to: .options) }
            case .options:
                primary(model.isUpdate ? "Update" : "Install", symbol: "arrow.down.circle") {
                    model.go(to: .install)
                }
            case .install:
                if model.errorMessage != nil {
                    primary("Try Again", symbol: "arrow.clockwise") {
                        Task { await model.runInstall() }
                    }
                } else {
                    primary("Installing…", symbol: nil) {}.disabled(true)
                }
            case .done:
                primary("Open ClipoMac", symbol: "paperclip") { model.finish() }
            }
        }
        .animation(.easeInOut(duration: 0.2), value: model.step)
    }

    private func primary(_ title: String, symbol: String?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(title)
                if let symbol { Image(systemName: symbol) }
            }
            .padding(.horizontal, 6)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .keyboardShortcut(.defaultAction)
    }
}

private struct SetupSidebar: View {
    @EnvironmentObject var model: SetupModel
    @State private var appeared = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 64, height: 64)
                .shadow(color: .black.opacity(0.18), radius: 6, y: 3)
                .scaleEffect(appeared ? 1 : 0.7)
                .opacity(appeared ? 1 : 0)
            Text(AppInfo.name)
                .font(.system(size: 17, weight: .semibold))
                .padding(.top, 10)
            Text("Version \(AppInfo.version)")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 0) {
                ForEach(SetupStep.allCases, id: \.self) { step in
                    StepRow(step: step)
                }
            }
            .padding(.top, 30)

            Spacer()
            Text("© 2026 \(AppInfo.developer)")
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 24)
        .padding(.top, 46)
        .padding(.bottom, 18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear {
            withAnimation(.spring(response: 0.55, dampingFraction: 0.65).delay(0.1)) { appeared = true }
        }
    }
}

private struct StepRow: View {
    @EnvironmentObject var model: SetupModel
    let step: SetupStep
    @State private var hovering = false

    private var isDone: Bool {
        step.rawValue < model.step.rawValue || (step == .done && model.step == .done)
    }
    private var isCurrent: Bool { step == model.step && !(step == .done) }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 0) {
                ZStack {
                    Circle()
                        .fill(isDone ? Color.green : (isCurrent ? Color.accentColor : Color.clear))
                        .frame(width: 18, height: 18)
                    Circle()
                        .stroke(isDone || isCurrent ? Color.clear : Color.secondary.opacity(0.5), lineWidth: 1.5)
                        .frame(width: 18, height: 18)
                    if isDone {
                        Image(systemName: "checkmark")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.white)
                            .transition(.scale.combined(with: .opacity))
                    } else if isCurrent {
                        Circle().fill(.white).frame(width: 6, height: 6)
                            .transition(.scale)
                    }
                }
                if step != SetupStep.allCases.last {
                    Capsule()
                        .fill(isDone ? Color.green.opacity(0.7) : Color.primary.opacity(0.12))
                        .frame(width: 2, height: 24)
                        .padding(.vertical, 3)
                }
            }
            Text(step.title)
                .font(.system(size: 13, weight: isCurrent ? .semibold : .regular))
                .underline(hovering && model.canJump(to: step))
                .foregroundStyle(step.rawValue <= model.step.rawValue ? Color.primary : Color.secondary)
                .padding(.top, 1)
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { if model.canJump(to: step) { model.go(to: step) } }
        .help(model.canJump(to: step) ? "Go back to \(step.title)" : "")
        .animation(.spring(response: 0.35, dampingFraction: 0.75), value: model.step)
    }
}

// MARK: - Step 1: Welcome

private struct WelcomeStep: View {
    @EnvironmentObject var model: SetupModel
    @State private var appeared = false

    private let features: [(String, Color, String, String)] = [
        ("lock.shield.fill", .blue, "Encrypted on your Mac",
         "Every clip is sealed with AES-256. The key never leaves your Keychain."),
        ("magnifyingglass", .purple, "Find anything you copied",
         "Text, images and files: search, filter and pin what matters."),
        ("command", .orange, "One shortcut away",
         "Press ⇧⌘V in any app, or click the paperclip in the menu bar.")
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text(model.isUpdate ? "Update ClipoMac" : "Welcome to ClipoMac")
                    .font(.system(size: 26, weight: .bold))
                Text(model.isUpdate
                     ? "A newer version is ready. Your clips and settings stay as they are."
                     : "Let's get your encrypted clipboard history set up. It takes a few seconds.")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
            .opacity(appeared ? 1 : 0)
            .offset(y: appeared ? 0 : 8)

            VStack(spacing: 8) {
                ForEach(features.indices, id: \.self) { i in
                    FeatureCard(symbol: features[i].0, color: features[i].1,
                                title: features[i].2, text: features[i].3)
                        .opacity(appeared ? 1 : 0)
                        .offset(x: appeared ? 0 : 24)
                        .animation(.spring(response: 0.5, dampingFraction: 0.8).delay(0.12 + Double(i) * 0.08),
                                   value: appeared)
                }
            }

            Spacer(minLength: 0)

            DeveloperCard()
                .opacity(appeared ? 1 : 0)
                .animation(.easeOut(duration: 0.4).delay(0.45), value: appeared)
                .padding(.bottom, 18)
        }
        .onAppear {
            withAnimation(.spring(response: 0.5, dampingFraction: 0.85)) { appeared = true }
        }
    }
}

private struct FeatureCard: View {
    let symbol: String
    let color: Color
    let title: String
    let text: String
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .background(RoundedRectangle(cornerRadius: 8).fill(color.gradient))
                .rotationEffect(.degrees(hovering ? -6 : 0))
                .scaleEffect(hovering ? 1.08 : 1)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Text(text).font(.system(size: 11.5)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(hovering ? 0.07 : 0.035)))
        .onHover { hovering = $0 }
        .animation(.spring(response: 0.3, dampingFraction: 0.6), value: hovering)
    }
}

private struct DeveloperCard: View {
    var body: some View {
        HStack(spacing: 12) {
            Text("MM")
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .frame(width: 36, height: 36)
                .background(Circle().fill(LinearGradient(colors: [.indigo, .blue],
                                                         startPoint: .topLeading, endPoint: .bottomTrailing)))
            VStack(alignment: .leading, spacing: 1) {
                Text("Developed by").font(.system(size: 10)).foregroundStyle(.secondary)
                Text(AppInfo.developer).font(.system(size: 13, weight: .semibold))
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 1) {
                Text("Version \(AppInfo.version)").font(.system(size: 11, weight: .medium))
                Text("macOS 13 or later").font(.system(size: 10)).foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.035)))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.primary.opacity(0.07)))
    }
}

// MARK: - Step 2: Location & options

private struct OptionsStep: View {
    @EnvironmentObject var model: SetupModel
    @State private var dropTargeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Choose where ClipoMac goes")
                .font(.system(size: 22, weight: .bold))

            label("Install the app in")
            if model.alreadyInApplications {
                ChoiceCard(icon: "checkmark.seal.fill", title: "Already in Applications",
                           subtitle: Installer.currentURL.deletingLastPathComponent().path,
                           selected: true, enabled: true) {}
            } else {
                HStack(spacing: 10) {
                    ForEach(AppLocation.allCases) { location in
                        ChoiceCard(icon: location == .system ? "macwindow" : "person.crop.square",
                                   title: location == .system ? "All users" : "Just me",
                                   subtitle: location.subtitle,
                                   selected: model.appLocation == location,
                                   enabled: location == .user || model.systemWritable) {
                            model.appLocation = location
                        }
                    }
                }
            }

            label("Keep encrypted history in")
            vaultCard

            label("Options")
            VStack(spacing: 0) {
                OptionRow(icon: "power", color: .green, title: "Open ClipoMac when I log in",
                          isOn: $model.launchAtLogin)
                Divider().padding(.leading, 40)
                OptionRow(icon: "photo", color: .pink, title: "Save copied images and screenshots",
                          isOn: $model.captureImages)
                Divider().padding(.leading, 40)
                OptionRow(icon: "key.fill", color: .gray, title: "Skip passwords from password managers",
                          isOn: $model.ignoreSensitive)
            }
            .padding(.horizontal, 10)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.035)))
        }
    }

    private func label(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.secondary)
            .padding(.bottom, -8)
    }

    private var vaultCard: some View {
        HStack(spacing: 12) {
            Image(systemName: dropTargeted ? "folder.fill.badge.plus" : "lock.square.stack.fill")
                .font(.system(size: 22))
                .foregroundStyle(Color.accentColor)
                .frame(width: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(dropTargeted ? "Drop to use this folder" : model.vaultFolder.deletingLastPathComponent().lastPathComponent + " › ClipoMac")
                    .font(.system(size: 12, weight: .semibold))
                Text(StorageLocation.display(model.vaultFolder))
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(model.vaultFolder.path)
                    .id(model.vaultFolder)
                    .transition(.opacity)
            }
            Spacer()
            Button("Choose…") { model.chooseVaultFolder() }
            Button("Default") { model.setVaultFolder(StorageLocation.defaultFolder) }
                .disabled(model.vaultFolder == StorageLocation.defaultFolder)
        }
        .controlSize(.small)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10)
            .fill(dropTargeted ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.035)))
        .overlay(RoundedRectangle(cornerRadius: 10)
            .strokeBorder(dropTargeted ? Color.accentColor : Color.primary.opacity(0.07),
                          style: StrokeStyle(lineWidth: dropTargeted ? 1.5 : 1, dash: dropTargeted ? [5, 3] : [])))
        .scaleEffect(dropTargeted ? 1.015 : 1)
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: dropTargeted)
        .onDrop(of: [UTType.fileURL.identifier], isTargeted: $dropTargeted) { providers in
            guard let provider = providers.first else { return false }
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url, url.hasDirectoryPath else { return }
                DispatchQueue.main.async { model.setVaultFolder(url) }
            }
            return true
        }
        .help("Tip: you can also drag a folder from Finder onto this card")
    }
}

private struct ChoiceCard: View {
    let icon: String
    let title: String
    let subtitle: String
    let selected: Bool
    let enabled: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 18))
                    .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 12.5, weight: .semibold))
                    Text(subtitle).font(.system(size: 10)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 15))
                    .foregroundStyle(selected ? Color.accentColor : Color.secondary.opacity(0.5))
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10)
                .fill(selected ? Color.accentColor.opacity(0.1) : Color.primary.opacity(hovering ? 0.07 : 0.035)))
            .overlay(RoundedRectangle(cornerRadius: 10)
                .strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.07),
                              lineWidth: selected ? 1.5 : 1))
            .contentShape(RoundedRectangle(cornerRadius: 10))
            .scaleEffect(hovering && !selected && enabled ? 1.015 : 1)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.45)
        .help(enabled ? "" : "Your account can't write to /Applications")
        .onHover { hovering = $0 }
        .animation(.spring(response: 0.28, dampingFraction: 0.7), value: selected)
        .animation(.easeOut(duration: 0.12), value: hovering)
    }
}

private struct OptionRow: View {
    let icon: String
    let color: Color
    let title: String
    @Binding var isOn: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(RoundedRectangle(cornerRadius: 6).fill(isOn ? color.gradient : Color.gray.opacity(0.5).gradient))
            Text(title).font(.system(size: 12))
            Spacer()
            Toggle("", isOn: $isOn.animation(.spring(response: 0.3, dampingFraction: 0.7)))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
        }
        .padding(.vertical, 7)
        .contentShape(Rectangle())
        .onTapGesture { withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { isOn.toggle() } }
    }
}

// MARK: - Step 3: Installing

private struct InstallStep: View {
    @EnvironmentObject var model: SetupModel

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Text(model.errorMessage == nil ? "Installing ClipoMac…" : "Installation didn't finish")
                .font(.system(size: 22, weight: .bold))

            HStack(alignment: .center, spacing: 28) {
                ProgressRing(progress: model.progress, failed: model.errorMessage != nil)
                    .frame(width: 104, height: 104)

                VStack(alignment: .leading, spacing: 14) {
                    ForEach(model.tasks) { task in
                        HStack(spacing: 10) {
                            ZStack {
                                switch task.state {
                                case .pending:
                                    Circle().stroke(Color.secondary.opacity(0.4), lineWidth: 1.5)
                                        .frame(width: 15, height: 15)
                                case .running:
                                    ProgressView().controlSize(.small)
                                case .done:
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(.green)
                                        .transition(.scale(scale: 0.3).combined(with: .opacity))
                                case .failed:
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundStyle(.red)
                                        .transition(.scale(scale: 0.3).combined(with: .opacity))
                                }
                            }
                            .font(.system(size: 15))
                            .frame(width: 18, height: 18)
                            Text(task.title)
                                .font(.system(size: 13, weight: task.state == .running ? .medium : .regular))
                                .foregroundStyle(task.state == .pending ? .secondary : .primary)
                        }
                        .opacity(task.state == .pending ? 0.6 : 1)
                    }
                }
            }

            if let error = model.errorMessage {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.red.opacity(0.08)))
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .task { await model.runInstall() }
    }
}

private struct ProgressRing: View {
    let progress: Double
    let failed: Bool

    var body: some View {
        ZStack {
            Circle().stroke(Color.primary.opacity(0.08), lineWidth: 9)
            Circle()
                .trim(from: 0, to: max(progress, 0.02))
                .stroke(failed ? AnyShapeStyle(Color.red) : AnyShapeStyle(
                            AngularGradient(colors: [.accentColor.opacity(0.6), .accentColor], center: .center)),
                        style: StrokeStyle(lineWidth: 9, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 0) {
                Text("\(Int(progress * 100))")
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .monospacedDigit()
                Text("percent")
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
            }
        }
        .animation(.easeInOut(duration: 0.45), value: progress)
    }
}

// MARK: - Step 4: Done

private struct DoneStep: View {
    @State private var drawn = false
    @State private var burst = false
    private let colors: [Color] = [.blue, .pink, .orange, .green, .purple, .yellow]

    var body: some View {
        VStack(spacing: 14) {
            Spacer()
            ZStack {
                ForEach(0..<18, id: \.self) { i in
                    let angle = Double(i) / 18 * 2 * .pi
                    Capsule()
                        .fill(colors[i % colors.count])
                        .frame(width: 4, height: 10)
                        .rotationEffect(.radians(angle + .pi / 2))
                        .offset(x: burst ? cos(angle) * 95 : 0, y: burst ? sin(angle) * 95 : 0)
                        .opacity(burst ? 0 : 1)
                }
                Circle().fill(Color.green.opacity(0.15))
                    .frame(width: 112, height: 112)
                    .scaleEffect(drawn ? 1 : 0.4)
                Circle().fill(Color.green.gradient)
                    .frame(width: 78, height: 78)
                    .scaleEffect(drawn ? 1 : 0.2)
                CheckmarkShape()
                    .trim(from: 0, to: drawn ? 1 : 0)
                    .stroke(.white, style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
                    .frame(width: 34, height: 26)
            }
            .frame(height: 130)

            Text("ClipoMac is installed")
                .font(.system(size: 24, weight: .bold))
                .opacity(drawn ? 1 : 0)
            Text("Look for the paperclip in your menu bar.")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .opacity(drawn ? 1 : 0)
            HStack(spacing: 6) {
                Text("Try it any time:").font(.system(size: 12)).foregroundStyle(.secondary)
                ForEach(["⇧", "⌘", "V"], id: \.self) { key in
                    Text(key)
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .frame(width: 28, height: 26)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.07)))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.primary.opacity(0.12)))
                }
            }
            .opacity(drawn ? 1 : 0)
            .offset(y: drawn ? 0 : 8)
            VStack(spacing: 3) {
                Text("If macOS asks to let ClipoMac use your Keychain, click Always Allow. It won't ask again.")
                Text("Tip: hold ⌘ and drag the paperclip to place it next to Wi-Fi.")
            }
            .font(.system(size: 11))
            .foregroundStyle(.tertiary)
            .multilineTextAlignment(.center)
            .padding(.top, 4)
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, 24)
        .onAppear {
            withAnimation(.spring(response: 0.55, dampingFraction: 0.62).delay(0.1)) { drawn = true }
            withAnimation(.easeOut(duration: 0.9).delay(0.2)) { burst = true }
        }
    }
}

private struct CheckmarkShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.midY))
        p.addLine(to: CGPoint(x: rect.minX + rect.width * 0.36, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        return p
    }
}

struct VisualEffectBackground: NSViewRepresentable {
    let material: NSVisualEffectView.Material

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
    }
}

import SwiftUI
import AppKit
import ApplicationServices
import ServiceManagement

struct SettingsView: View {
    @EnvironmentObject var store: ClipStore

    @AppStorage(Prefs.paused) private var paused = false
    @AppStorage(Prefs.captureImages) private var captureImages = true
    @AppStorage(Prefs.ignoreSensitive) private var ignoreSensitive = true
    @AppStorage(Prefs.autoPaste) private var autoPaste = false
    @AppStorage(Prefs.maxText) private var maxText = 200
    @AppStorage(Prefs.maxImages) private var maxImages = 50
    @AppStorage(Prefs.maxFiles) private var maxFiles = 100
    @AppStorage(Prefs.retentionDays) private var retentionDays = 0
    @AppStorage(Prefs.transparency) private var transparency = 0.0
    @AppStorage(Prefs.hideFromCapture) private var hideFromCapture = true

    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var axTrusted = AXIsProcessTrusted()
    @State private var confirmClear = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                Button { store.showingSettings = false } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "chevron.left").font(.system(size: 11, weight: .semibold))
                        Text("Back").font(.system(size: 12))
                    }
                    .foregroundStyle(Color.accentColor)
                }
                .buttonStyle(.plain)
                Spacer()
                Text("Settings").font(.system(size: 13, weight: .semibold))
                Spacer()
                Color.clear.frame(width: 44, height: 1)
            }
            .padding(.horizontal, 12)
            .frame(height: 42)
            HairlineDivider()

            ScrollView {
                VStack(spacing: 14) {
                    section("Appearance") {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("Transparency").font(.system(size: 12))
                                Spacer()
                                Text("\(Int(transparency / 0.8 * 100))%")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                            HStack(spacing: 8) {
                                Image(systemName: "square.fill")
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                                    .help("Solid")
                                Slider(value: $transparency, in: 0...0.8)
                                    .controlSize(.small)
                                Image(systemName: "square.dashed")
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                                    .help("See-through")
                            }
                        }
                        .padding(.vertical, 7)
                    }

                    section("Recording") {
                        toggleRow("Pause recording", "Nothing new is saved while paused.", $paused)
                        rowDivider
                        toggleRow("Save images", "Screenshots and copied pictures.", $captureImages)
                        rowDivider
                        toggleRow("Skip passwords", "Ignore secret items and anything copied in password managers or Keychain.", $ignoreSensitive)
                    }

                    section("Privacy") {
                        toggleRow("Hide from screenshots", "Keeps your history out of screenshots, recordings and screen sharing.", $hideFromCapture)
                    }

                    section("Pasting") {
                        toggleRow("Paste after picking", "Puts the clip straight into the app you were in.", $autoPaste)
                            .onChange(of: autoPaste) { on in if on { requestAccessibility() } }
                        if autoPaste && !axTrusted {
                            rowDivider
                            HStack {
                                Label("Needs Accessibility permission", systemImage: "exclamationmark.triangle.fill")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.orange)
                                Spacer()
                                Button("Grant…") { requestAccessibility() }.controlSize(.small)
                            }
                            .padding(.vertical, 6)
                        }
                    }

                    section("Storage") {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Keep up to").font(.system(size: 12, weight: .medium))
                            Text("When a type reaches its limit, its oldest clip is deleted automatically. Pinned clips are never deleted.")
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.top, 7)
                        .padding(.bottom, 2)
                        limitRow("Text", style: .text, count: store.count(of: .text), selection: $maxText,
                                 options: [25, 50, 100, 200, 500, 1000, 2000])
                        limitRow("Images", style: .image, count: store.count(of: .image), selection: $maxImages,
                                 options: [10, 25, 50, 100, 200, 500])
                        limitRow("Files", style: .file, count: store.count(of: .file), selection: $maxFiles,
                                 options: [25, 50, 100, 200, 500, 1000])
                        rowDivider
                        pickerRow("Auto-delete after", selection: $retentionDays) {
                            Text("Never").tag(0)
                            Text("1 day").tag(1)
                            Text("7 days").tag(7)
                            Text("30 days").tag(30)
                            Text("90 days").tag(90)
                        }
                        rowDivider
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Vault folder").font(.system(size: 12))
                            HStack(spacing: 6) {
                                Image(systemName: "folder.fill")
                                    .font(.system(size: 11))
                                    .foregroundStyle(Color.accentColor)
                                Text(StorageLocation.display(store.folder))
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                    .help(store.folder.path)
                            }
                            Text("\(store.items.count) clips · \(ByteCountFormatter.string(fromByteCount: store.diskUsage, countStyle: .file)) · encrypted, readable only in ClipoMac")
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                            HStack {
                                Button("Change…") { store.chooseNewLocation() }
                                Button("Show in Finder") { store.showInFinder() }
                            }
                            .controlSize(.small)
                        }
                        .padding(.vertical, 6)
                        rowDivider
                        if confirmClear {
                            HStack {
                                Text("Delete all unpinned clips?")
                                    .font(.system(size: 12))
                                    .foregroundStyle(.red)
                                Spacer()
                                Button("Cancel") { confirmClear = false }
                                Button("Delete") {
                                    store.clearHistory()
                                    confirmClear = false
                                }
                                .tint(.red)
                                .buttonStyle(.borderedProminent)
                            }
                            .controlSize(.small)
                            .padding(.vertical, 6)
                        } else {
                            HStack {
                                Text("Clear history").font(.system(size: 12))
                                Spacer()
                                Button("Clear…") { confirmClear = true }.controlSize(.small)
                            }
                            .padding(.vertical, 6)
                        }
                    }

                    section("General") {
                        toggleRow("Launch at login", "macOS lists this under Login Items & Extensions.", $launchAtLogin)
                            .onChange(of: launchAtLogin) { on in setLaunchAtLogin(on) }
                        rowDivider
                        HStack {
                            Text("Background permission").font(.system(size: 12))
                            Spacer()
                            Button("Open Login Items…") { SMAppService.openSystemSettingsLoginItems() }
                                .controlSize(.small)
                        }
                        .padding(.vertical, 6)
                        rowDivider
                        HStack {
                            Text("Open ClipoMac").font(.system(size: 12))
                            Spacer()
                            Keycap(text: "⇧⌘V")
                        }
                        .padding(.vertical, 6)
                    }

                    VStack(spacing: 4) {
                        Text("\(AppInfo.name) \(AppInfo.version)")
                            .font(.system(size: 11, weight: .medium))
                        Text("Developed by \(AppInfo.developer)")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        Button("Quit ClipoMac") { NSApp.terminate(nil) }
                            .controlSize(.small)
                            .padding(.top, 6)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                }
                .padding(12)
            }
        }
        .onChange(of: maxText) { _ in store.applyLimits() }
        .onChange(of: maxImages) { _ in store.applyLimits() }
        .onChange(of: maxFiles) { _ in store.applyLimits() }
        .onChange(of: retentionDays) { _ in store.applyLimits() }
        .onAppear {
            axTrusted = AXIsProcessTrusted()
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }

    // MARK: Building blocks

    private var rowDivider: some View { HairlineDivider() }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title.uppercased())
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.leading, 4)
            VStack(spacing: 0) { content() }
                .padding(.horizontal, 10)
                .padding(.vertical, 2)
                .background(RoundedRectangle(cornerRadius: 9).fill(Theme.fieldFill))
        }
    }

    private func toggleRow(_ title: String, _ subtitle: String?, _ value: Binding<Bool>) -> some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 12))
                if let subtitle {
                    Text(subtitle).font(.system(size: 10)).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Toggle("", isOn: value)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
        }
        .padding(.vertical, 7)
    }

    private func limitRow(_ title: String, style: ClipStyle, count: Int,
                          selection: Binding<Int>, options: [Int]) -> some View {
        HStack(spacing: 8) {
            ClipBadge(style: style)
                .scaleEffect(0.9)
                .frame(width: 22, height: 22)
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(.system(size: 12))
                Text("\(count) saved").font(.system(size: 10)).foregroundStyle(.secondary)
            }
            Spacer()
            Picker("", selection: selection) {
                ForEach(options, id: \.self) { Text("\($0)").tag($0) }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .controlSize(.small)
            .fixedSize()
        }
        .padding(.vertical, 4)
    }

    private func pickerRow<V: Hashable, Options: View>(_ title: String, selection: Binding<V>,
                                                       @ViewBuilder options: () -> Options) -> some View {
        HStack {
            Text(title).font(.system(size: 12))
            Spacer()
            Picker("", selection: selection, content: options)
                .labelsHidden()
                .pickerStyle(.menu)
                .controlSize(.small)
                .fixedSize()
        }
        .padding(.vertical, 5)
    }

    // MARK: Actions

    private func requestAccessibility() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        axTrusted = AXIsProcessTrustedWithOptions(options)
    }

    private func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }
}

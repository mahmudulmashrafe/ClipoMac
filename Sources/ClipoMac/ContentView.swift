import SwiftUI
import AppKit

// MARK: - Shared styling

enum Theme {
    static let hairline = Color.primary.opacity(0.08)
    static let fieldFill = Color.primary.opacity(0.06)
    static let selection = Color.accentColor.opacity(0.22)
    static let hover = Color.primary.opacity(0.08)
    /// Every other row gets a light tint so records are easy to tell apart.
    static let stripe = Color.primary.opacity(0.045)
}

struct Keycap: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .medium, design: .rounded))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 4)
            .frame(minWidth: 16, minHeight: 15)
            .background(RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(0.08)))
    }
}

struct HairlineDivider: View {
    var body: some View { Rectangle().fill(Theme.hairline).frame(height: 1) }
}

struct IconButton: View {
    let symbol: String
    let help: String
    var tint: Color = .secondary
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(tint)
                .frame(width: 24, height: 24)
                .background(RoundedRectangle(cornerRadius: 6).fill(hovering ? Theme.hover : .clear))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
    }
}

// MARK: - Main view

struct ContentView: View {
    @EnvironmentObject var store: ClipStore
    let onPick: (ClipItem) -> Void
    let onClose: () -> Void

    @AppStorage(Prefs.paused) private var paused = false
    @FocusState private var searchFocused: Bool
    @Namespace private var chips

    private let snappy = Animation.spring(response: 0.28, dampingFraction: 0.86)

    var body: some View {
        ZStack {
            if let error = store.vaultError {
                VaultErrorView(message: error)
                    .transition(.opacity)
            } else if store.showingSettings {
                SettingsView()
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            } else {
                VStack(spacing: 0) {
                    header
                    if store.clipboardBlocked { blockedBanner }
                    filterBar
                    HairlineDivider()
                    historyList
                    HairlineDivider()
                    footer
                }
                .transition(.move(edge: .leading).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.22), value: store.showingSettings)
        .animation(.easeInOut(duration: 0.2), value: store.vaultError)
        .frame(width: ClipPanel.size.width, height: ClipPanel.size.height)
        .clipped()
        .onReceive(NotificationCenter.default.publisher(for: .clipVaultDidOpen)) { _ in
            DispatchQueue.main.async { searchFocused = true }
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                TextField("Search clipboard history", text: $store.query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .focused($searchFocused)
                if !store.query.isEmpty {
                    Button { store.query = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 9)
            .frame(height: 30)
            .background(RoundedRectangle(cornerRadius: 8).fill(Theme.fieldFill))

            IconButton(symbol: paused ? "play.fill" : "pause.fill",
                       help: paused ? "Resume recording" : "Pause recording",
                       tint: paused ? .orange : .secondary) { paused.toggle() }
            IconButton(symbol: "gearshape", help: "Settings (⌘,)") { store.showingSettings = true }
        }
        .padding(.horizontal, 10)
        .padding(.top, 10)
        .padding(.bottom, 8)
    }

    private var blockedBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "hand.raised.fill").foregroundStyle(.orange)
            Text("macOS is blocking clipboard access, so nothing new is saved.")
                .font(.system(size: 11))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button("Allow…") { store.openPasteboardPrivacySettings() }
                .controlSize(.small)
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.orange.opacity(0.12)))
        .padding(.horizontal, 10)
        .padding(.bottom, 8)
    }

    private var filterBar: some View {
        HStack(spacing: 4) {
            ForEach(ClipFilter.allCases) { f in
                let selected = store.filter == f
                Button {
                    withAnimation(snappy) { store.filter = f }
                } label: {
                    Text(f.title)
                        .font(.system(size: 11, weight: selected ? .semibold : .regular))
                        .foregroundStyle(selected ? Color.white : Color.secondary)
                        .padding(.horizontal, 9)
                        .frame(height: 22)
                        .background {
                            if selected {
                                Capsule().fill(Color.accentColor)
                                    .matchedGeometryEffect(id: "chip", in: chips)
                            } else {
                                Capsule().fill(Theme.fieldFill)
                            }
                        }
                }
                .buttonStyle(.plain)
            }
            Spacer()
            if paused {
                Label("Paused", systemImage: "pause.circle.fill")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.orange)
            }
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 8)
    }

    // MARK: List

    @ViewBuilder
    private var historyList: some View {
        let list = store.filtered
        if list.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: store.query.isEmpty ? "paperclip" : "magnifyingglass")
                    .font(.system(size: 28, weight: .light))
                    .foregroundStyle(.tertiary)
                Text(emptyTitle)
                    .font(.system(size: 13, weight: .medium))
                Text(emptySubtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(30)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 1) {
                        ForEach(Array(list.enumerated()), id: \.element.id) { index, item in
                            ClipRow(item: item,
                                    index: index,
                                    striped: index % 2 == 1,
                                    selected: store.selection == item.id,
                                    preview: preview(for: item),
                                    onPin: { store.togglePin(item) },
                                    onDelete: { store.delete(item) })
                                .id(item.id)
                                .transition(.opacity.combined(with: .scale(scale: 0.97, anchor: .top)))
                                .contentShape(Rectangle())
                                .onTapGesture { onPick(item) }
                                .onHover { inside in if inside { store.selection = item.id } }
                                .contextMenu {
                                    Button("Copy") { onPick(item) }
                                    Button(item.pinned ? "Unpin" : "Pin") { store.togglePin(item) }
                                    Divider()
                                    Button("Delete") { store.delete(item) }
                                }
                        }
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 6)
                    .animation(snappy, value: list.map(\.id))
                }
                .onChange(of: store.scrollTarget) { id in
                    guard let id else { return }
                    withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(id) }
                }
            }
        }
    }

    private func preview(for item: ClipItem) -> NSImage? {
        item.kind == .image ? store.thumbnail(for: item) : nil
    }

    private var emptyTitle: String {
        if !store.query.isEmpty { return "No results" }
        return store.filter == .all ? "Nothing copied yet" : "No \(store.filter.title.lowercased()) clips"
    }

    private var emptySubtitle: String {
        if !store.query.isEmpty { return "Try a different search." }
        return "Copy anything with ⌘C and it will appear here, encrypted."
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 6) {
            if let item = store.selectedItem {
                Image(systemName: item.kind.symbol)
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
                Text(item.stats)
                    .lineLimit(1)
                    .truncationMode(.middle)
            } else {
                Image(systemName: "lock.fill").font(.system(size: 9))
                Text("\(store.items.count) clips · encrypted")
            }
            Spacer(minLength: 8)
            Keycap(text: "↩")
            Text("paste")
            Keycap(text: "⌘P")
            Text("pin")
        }
        .font(.system(size: 11))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
        .frame(height: 30)
    }
}

// MARK: - Row

struct ClipRow: View {
    let item: ClipItem
    let index: Int
    let striped: Bool
    let selected: Bool
    let preview: NSImage?
    let onPin: () -> Void
    let onDelete: () -> Void

    @State private var hovering = false

    var body: some View {
        HStack(spacing: 10) {
            leading
            Text(item.previewTitle)
                .font(.system(size: 13))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 6)

            if hovering || selected {
                HStack(spacing: 0) {
                    IconButton(symbol: item.pinned ? "pin.slash" : "pin",
                               help: item.pinned ? "Unpin" : "Pin — never auto-deleted",
                               action: onPin)
                    IconButton(symbol: "trash", help: "Delete (⌘⌫)", action: onDelete)
                }
            } else if item.pinned {
                Image(systemName: "pin.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(.orange)
            }
            if index < 9 {
                Keycap(text: "⌘\(index + 1)")
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 33)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(selected ? Theme.selection
                      : hovering ? Theme.hover
                      : striped ? Theme.stripe : Color.clear)
        )
        .animation(.easeOut(duration: 0.12), value: selected)
        .animation(.easeOut(duration: 0.12), value: hovering)
        .onHover { hovering = $0 }
    }

    @ViewBuilder
    private var leading: some View {
        if item.kind == .image, let preview {
            Image(nsImage: preview)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: 24, height: 24)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.hairline))
        } else {
            ClipBadge(style: item.style)
        }
    }
}

// MARK: - Vault error

struct VaultErrorView: View {
    @EnvironmentObject var store: ClipStore
    let message: String
    @State private var confirmReset = false

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "lock.shield")
                .font(.system(size: 34, weight: .light))
                .foregroundStyle(.orange)
            Text("Vault locked")
                .font(.system(size: 15, weight: .semibold))
            Text(message)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if confirmReset {
                Text("This deletes every saved clip and the encryption key. It can't be undone.")
                    .font(.system(size: 11))
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
                HStack {
                    Button("Cancel") { confirmReset = false }
                    Button("Delete Everything") { store.resetVault() }
                        .tint(.red)
                        .buttonStyle(.borderedProminent)
                }
            } else {
                HStack {
                    Button("Retry") { store.retry() }
                        .buttonStyle(.borderedProminent)
                    Button("Reset Vault…") { confirmReset = true }
                }
            }
        }
        .controlSize(.regular)
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

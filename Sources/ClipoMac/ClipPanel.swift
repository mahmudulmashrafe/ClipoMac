import AppKit
import SwiftUI

/// A borderless, translucent panel that drops down from the menu bar icon.
/// It is "non-activating": it takes keyboard focus without pulling your
/// current app to the background, so auto-paste goes back to the right place.
final class ClipPanel: NSPanel {
    static let size = NSSize(width: 360, height: 470)
    static let cornerRadius: CGFloat = 12

    init<Content: View>(rootView: Content) {
        super.init(contentRect: NSRect(origin: .zero, size: Self.size),
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered,
                   defer: false)
        isFloatingPanel = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        isMovable = false
        isReleasedWhenClosed = false
        animationBehavior = .utilityWindow

        // Container clips everything to the rounded shape, including while the
        // panel unfolds from the icon.
        let container = NSView(frame: NSRect(origin: .zero, size: Self.size))
        container.wantsLayer = true
        container.layer?.cornerRadius = Self.cornerRadius
        container.layer?.masksToBounds = true

        // Frosted-glass background. Its opacity is adjustable in Settings:
        // lower = more of your desktop shows through.
        let glass = NSVisualEffectView(frame: container.bounds)
        glass.material = .popover
        glass.blendingMode = .behindWindow
        glass.state = .active
        glass.maskImage = Self.roundedMask(radius: Self.cornerRadius)
        glass.autoresizingMask = [.width, .height]
        container.addSubview(glass)
        self.glass = glass

        // The content stays full size and pinned to the top-left, so when the
        // window grows out of the icon it reveals the content instead of squashing it.
        let host = NSHostingView(rootView: rootView)
        host.frame = container.bounds
        host.autoresizingMask = [.maxXMargin, .minYMargin]
        container.addSubview(host)

        // Hairline border so the edge stays crisp on any wallpaper.
        let border = BorderView(frame: container.bounds, radius: Self.cornerRadius)
        border.autoresizingMask = [.width, .height]
        container.addSubview(border)

        contentView = container
        applyTransparency()
        applyPrivacy()
    }

    /// Keeps your clipboard history out of screenshots, screen recordings and
    /// screen sharing (video calls), unless you turn this off in Settings.
    func applyPrivacy() {
        sharingType = UserDefaults.standard.bool(forKey: Prefs.hideFromCapture) ? .none : .readOnly
    }

    private var glass: NSVisualEffectView?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// Reads the "Transparency" setting (0 = solid glass, 1 = very see-through).
    func applyTransparency() {
        let transparency = UserDefaults.standard.double(forKey: Prefs.transparency)
        glass?.alphaValue = CGFloat(1.0 - min(max(transparency, 0), 0.8))
    }

    /// The full-size frame: its top-left corner sits under the menu bar icon,
    /// and it extends to the right (or left, if there isn't room near the screen edge).
    func targetFrame(below button: NSStatusBarButton) -> NSRect? {
        guard let buttonWindow = button.window else { return nil }
        let buttonRect = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
        let visible = (buttonWindow.screen ?? NSScreen.main)?.visibleFrame ?? .zero

        var x = buttonRect.minX - 4
        x = min(max(x, visible.minX + 6), visible.maxX - Self.size.width - 6)
        let y = buttonRect.minY - Self.size.height - 5
        return NSRect(x: x, y: y, width: Self.size.width, height: Self.size.height)
    }

    /// A small frame at the icon that the panel grows out of.
    func originFrame(for target: NSRect, below button: NSStatusBarButton) -> NSRect {
        var iconX = target.minX
        if let w = button.window {
            iconX = w.convertToScreen(button.convert(button.bounds, to: nil)).minX - 4
        }
        let x = min(max(iconX, target.minX), target.maxX - 44)
        return NSRect(x: x, y: target.maxY - 30, width: 44, height: 30)
    }

    private static func roundedMask(radius: CGFloat) -> NSImage {
        let edge = radius * 2 + 1
        let image = NSImage(size: NSSize(width: edge, height: edge), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }
}

private final class BorderView: NSView {
    private let radius: CGFloat

    init(frame: NSRect, radius: CGFloat) {
        self.radius = radius
        super.init(frame: frame)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }   // clicks pass through

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: radius, yRadius: radius)
        path.lineWidth = 1
        NSColor.separatorColor.setStroke()
        path.stroke()
    }
}

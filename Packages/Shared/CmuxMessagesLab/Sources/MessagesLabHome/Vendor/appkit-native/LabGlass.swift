import AppKit

// Liquid Glass with a macOS 14 and 15 fallback (cmux-next vendors these files
// and supports macOS 14; cx-3cb). On macOS 26 and newer every surface is the
// system NSGlassEffectView / NSGlassEffectContainerView, configured exactly as
// before, so 26 and 27 draw the same pixels. Below 26 the surface is an
// NSVisualEffectView with the same corner radius and content view, and the
// container is a plain view (glass shapes do not merge there).

/// A glass surface: the system glass view on macOS 26, a visual-effect
/// stand-in below. Same names as NSGlassEffectView, so call sites do not change.
@MainActor
protocol LabGlassSurface: NSView {
    var contentView: NSView? { get set }
    var cornerRadius: CGFloat { get set }
    /// cmux: the glass's tint (NSGlassEffectView.tintColor); nil is the system glass.
    var tintColor: NSColor? { get set }
}

/// A glass container: the system container on macOS 26, a plain view below.
@MainActor
protocol LabGlassContainer: NSView {
    var contentView: NSView? { get set }
    var spacing: CGFloat { get set }
}

@available(macOS 26, *)
extension NSGlassEffectView: LabGlassSurface {}

@available(macOS 26, *)
extension NSGlassEffectContainerView: LabGlassContainer {}

/// Makes the glass views for the running macOS.
@MainActor
enum LabGlass {
    /// A regular-style glass surface (NSGlassEffectView on macOS 26 and newer).
    static func surface(frame: NSRect = .zero) -> any LabGlassSurface {
        if #available(macOS 26, *) {
            let glass = NSGlassEffectView(frame: frame)
            glass.style = .regular
            return glass
        }
        return LegacyGlassView(frame: frame)
    }

    /// A glass container (NSGlassEffectContainerView on macOS 26 and newer).
    static func container() -> any LabGlassContainer {
        if #available(macOS 26, *) { return StillGlassContainerView() }  // cmux: keeps still through a window resize
        return LegacyGlassContainerView()
    }
}

/// cmux: a system glass container that, while its window is resized live, skips a layout that finds it as it was laid
/// out last: the same place and size in the window, backing scale and appearance, and nothing under it waiting for
/// layout. A container's layout re-renders its SwiftUI glass graph, and AppKit marks every container for layout
/// whenever any ancestor's frame changes (its geometry-in-window note), so in a window resize step Home's compose bar
/// containers re-rendered once or twice each with nothing changed (the "+" container in every step, 0.6 ms of a 21 ms
/// step, bench 2026-12-02). One layout runs when the resize ends, so whatever was skipped lands then.
@available(macOS 26, *)
final class StillGlassContainerView: NSGlassEffectContainerView {
    private struct Look: Equatable {
        var place: CGRect
        var scale: CGFloat
        var appearance: NSAppearance.Name
    }

    /// What the last layout drew for.
    private var laidOut: Look?
    /// A layout was skipped in this live resize.
    private var owesLayout = false
    /// Layouts that rendered the glass, and layouts skipped as still (tests).
    private(set) var layoutsRun = 0
    private(set) var layoutsSkipped = 0

    private var look: Look? {
        guard let window else { return nil }
        return Look(place: convert(bounds, to: nil), scale: window.backingScaleFactor, appearance: effectiveAppearance.name)
    }

    /// Whether a view under this one waits for layout (a skipped walk would leave it waiting).
    private var subtreeAwaitsLayout: Bool {
        var views = subviews
        while let view = views.popLast() {
            if view.needsLayout { return true }
            views.append(contentsOf: view.subviews)
        }
        return false
    }

    // AppKit lays out a view's subtree through this, not `layout()`; the container renders its glass in it.
    @objc(_layoutSubtreeWithOldSize:)
    func layoutSubtree(withOldSize oldSize: NSSize) {
        let now = look
        if window?.inLiveResize == true, let now, now == laidOut, !subtreeAwaitsLayout {
            needsLayout = false
            owesLayout = true
            layoutsSkipped += 1
            return
        }
        typealias Method = @convention(c) (NSView, Selector, NSSize) -> Void
        let selector = NSSelectorFromString("_layoutSubtreeWithOldSize:") // crash-allow: AppKit private selector, called only when NSGlassEffectContainerView responds to it
        if NSGlassEffectContainerView.instancesRespond(to: selector),
           let implementation = class_getMethodImplementation(NSGlassEffectContainerView.self, selector) {
            unsafeBitCast(implementation, to: Method.self)(self, selector, oldSize)
        }
        layoutsRun += 1
        laidOut = now
    }

    override func viewDidEndLiveResize() {
        super.viewDidEndLiveResize()
        layOutWhatWasSkipped()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        laidOut = nil  // another window (or none) draws for another place
        layOutWhatWasSkipped()
    }

    private func layOutWhatWasSkipped() {
        guard owesLayout else { return }
        owesLayout = false
        needsLayout = true
    }
}

/// macOS 14 and 15: a behind-window-content blur with the glass view's corner
/// radius; its content view fills it, as in NSGlassEffectView.
final class LegacyGlassView: NSVisualEffectView, LabGlassSurface {
    var contentView: NSView? {
        didSet {
            guard oldValue !== contentView else { return }
            oldValue?.removeFromSuperview()
            guard let contentView else { return }
            contentView.frame = bounds
            contentView.autoresizingMask = [.width, .height]
            addSubview(contentView)
        }
    }

    var cornerRadius: CGFloat = 0 {
        didSet {
            layer?.cornerRadius = cornerRadius
            layer?.masksToBounds = cornerRadius > 0
        }
    }

    /// cmux: the tint over the blur, as NSGlassEffectView's.
    var tintColor: NSColor? {
        didSet { layer?.backgroundColor = tintColor?.cgColor }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        material = .popover
        blendingMode = .withinWindow
        state = .active  // cmux: the same glass when Home's window is not key (ChatController.followsKeyWindow)
    }

    required init?(coder: NSCoder) { nil }
}

/// macOS 14 and 15: holds its content view at its own size; `spacing` is kept
/// only so call sites stay the same (shapes do not merge without system glass).
final class LegacyGlassContainerView: NSView, LabGlassContainer {
    var spacing: CGFloat = 0

    var contentView: NSView? {
        didSet {
            guard oldValue !== contentView else { return }
            oldValue?.removeFromSuperview()
            guard let contentView else { return }
            contentView.frame = bounds
            contentView.autoresizingMask = [.width, .height]
            addSubview(contentView)
        }
    }
}

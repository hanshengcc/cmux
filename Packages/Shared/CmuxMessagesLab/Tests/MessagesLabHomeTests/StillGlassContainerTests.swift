import AppKit
import Testing
@testable import MessagesLabHome

/// AppKit marks a glass container for layout whenever any ancestor's frame changes (its geometry-in-window note), and
/// the container's layout re-renders its SwiftUI glass graph. In a window resize step Home's compose bar containers
/// re-rendered once or twice each with nothing about them changed (bench 2026-12-02). While the window is resized live,
/// a layout that finds the container as it last drew is skipped, and one layout runs when the resize ends.
@MainActor @Suite(.serialized) struct StillGlassContainerTests {
    /// A window whose live resize the test turns on and off.
    final class LiveWindow: NSWindow {
        var live = false
        override var inLiveResize: Bool { live }
    }

    /// A container holding one glass, in an offscreen window, laid out once.
    @available(macOS 26, *)
    private func setUp() -> (LiveWindow, NSView, StillGlassContainerView, NSView) {
        let window = LiveWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 400), styleMask: [.titled],
                                backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        window.contentView = root
        let container = StillGlassContainerView(frame: NSRect(x: 20, y: 20, width: 200, height: 60))
        let content = NSView(frame: container.bounds)
        container.contentView = content
        let glass = LabGlass.surface(frame: NSRect(x: 10, y: 10, width: 40, height: 40))
        content.addSubview(glass)
        root.addSubview(container)
        root.layoutSubtreeIfNeeded()
        return (window, root, container, content)
    }

    @Test func aLiveResizeSkipsAStillContainersLayoutAndLaysItOutWhenTheResizeEnds() {
        guard #available(macOS 26, *) else { return }
        let (window, root, container, _) = setUp()
        defer { window.close() }
        let drawn = container.layoutsRun
        #expect(drawn > 0)

        window.live = true
        container.needsLayout = true  // an ancestor's frame changed: AppKit's geometry note marks the container
        root.layoutSubtreeIfNeeded()
        #expect(container.layoutsRun == drawn)
        #expect(container.layoutsSkipped == 1)
        #expect(!container.needsLayout)

        window.live = false
        container.viewDidEndLiveResize()
        #expect(container.needsLayout)
        root.layoutSubtreeIfNeeded()
        #expect(container.layoutsRun == drawn + 1)
    }

    @Test func aLiveResizeLaysOutAContainerThatMovedResizedOrWaitsBelow() {
        guard #available(macOS 26, *) else { return }
        let (window, root, container, content) = setUp()
        defer { window.close() }
        window.live = true
        var drawn = container.layoutsRun

        container.setFrameOrigin(NSPoint(x: 30, y: 20))  // another place in the window
        container.needsLayout = true
        root.layoutSubtreeIfNeeded()
        drawn += 1
        #expect(container.layoutsRun == drawn)

        container.setFrameSize(NSSize(width: 240, height: 60))  // another size
        container.needsLayout = true
        root.layoutSubtreeIfNeeded()
        drawn += 1
        #expect(container.layoutsRun == drawn)

        container.needsLayout = true
        content.needsLayout = true  // a view under it waits for layout
        root.layoutSubtreeIfNeeded()
        drawn += 1
        #expect(container.layoutsRun == drawn)

        container.appearance = NSAppearance(named: container.effectiveAppearance.name == .darkAqua ? .aqua : .darkAqua)
        container.needsLayout = true  // another appearance draws other glass
        root.layoutSubtreeIfNeeded()
        drawn += 1
        #expect(container.layoutsRun == drawn)
        #expect(container.layoutsSkipped == 0)
    }

    @Test func outsideALiveResizeEveryLayoutRenders() {
        guard #available(macOS 26, *) else { return }
        let (window, root, container, _) = setUp()
        defer { window.close() }
        let drawn = container.layoutsRun
        for _ in 0..<3 {
            container.needsLayout = true
            root.layoutSubtreeIfNeeded()
        }
        #expect(container.layoutsRun == drawn + 3)
        #expect(container.layoutsSkipped == 0)
    }
}

import AppKit
import SwiftUI

/// The transparent overlay preserves the native status button's click handling.
@MainActor
final class StatusTrackingView: NSView {
    var onEnter: (() -> Void)?
    var onExit: (() -> Void)?
    private var hoverArea: NSTrackingArea?

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(rect: .zero,
                                  options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        hoverArea = area
    }

    override func mouseEntered(with event: NSEvent) { onEnter?() }
    override func mouseExited(with event: NSEvent) { onExit?() }
}

@MainActor
final class PanelHostingView<Content: View>: NSHostingView<Content> {
    var onEnter: (() -> Void)?
    var onExit: (() -> Void)?
    private var hoverArea: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(rect: .zero,
                                  options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        hoverArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        onEnter?()
    }
    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        onExit?()
    }
}

@MainActor
final class TodoPanel: NSPanel {
    var allowsKeyboardFocus = false
    override var canBecomeKey: Bool { allowsKeyboardFocus }
    override var canBecomeMain: Bool { false }
}

/// Use native tracking for each row even when the nonactivating panel isn't key.
struct RowHoverObserver: NSViewRepresentable {
    let onChange: (Bool) -> Void

    func makeNSView(context: Context) -> RowHoverView {
        let view = RowHoverView()
        view.onChange = onChange
        return view
    }

    func updateNSView(_ view: RowHoverView, context: Context) {
        view.onChange = onChange
        view.refreshAfterLayout()
    }
}

@MainActor
final class RowHoverView: NSView {
    private static let rows = NSHashTable<RowHoverView>.weakObjects()
    static func refreshPointerLocations() {
        for row in rows.allObjects { row.reportPointerLocation() }
    }
    private func reportPointerLocation() {
        guard let window, window.isVisible else { onChange?(false); return }
        let region = convert(visibleRect, to: nil)
        onChange?(region.contains(window.convertPoint(fromScreen: NSEvent.mouseLocation)))
    }
    var onChange: ((Bool) -> Void)?
    private var area: NSTrackingArea?
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area { removeTrackingArea(area) }
        let newArea = NSTrackingArea(rect: .zero,
                                     options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                     owner: self, userInfo: nil)
        addTrackingArea(newArea)
        area = newArea
        refreshAfterLayout()
    }

    override func setFrameOrigin(_ newOrigin: NSPoint) {
        super.setFrameOrigin(newOrigin)
        refreshAfterLayout()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        refreshAfterLayout()
    }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { Self.rows.add(self) }
        refreshAfterLayout()
    }

    func refreshAfterLayout() {
        DispatchQueue.main.async { [weak self] in
            guard let self, let window = self.window else { return }
            // SwiftUI can move a retained row between sections before AppKit
            // has laid out its background view. Read geometry after layout.
            window.contentView?.layoutSubtreeIfNeeded()
            self.reportPointerLocation()
        }
    }

    override func mouseEntered(with event: NSEvent) { onChange?(true) }
    override func mouseExited(with event: NSEvent) { onChange?(false) }
}

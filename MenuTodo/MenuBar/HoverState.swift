import Foundation

/// Deadlines use system uptime so changing the wall clock cannot interrupt hover.
struct HoverState {
    enum Transition: Equatable {
        case open, close
    }

    struct Pending: Equatable {
        let transition: Transition
        let deadline: TimeInterval
    }

    static let openDelay: TimeInterval = 0.150
    static let closeDelay: TimeInterval = 0.350

    private(set) var isInteractionLocked = false
    private(set) var isVisible = false
    private(set) var pending: Pending?

    mutating func enterIcon(at time: TimeInterval) {
        pending = isVisible ? nil : Pending(transition: .open, deadline: time + Self.openDelay)
    }

    mutating func enterPanel() {
        if isVisible { pending = nil }
    }

    mutating func leaveRegion(at time: TimeInterval) {
        guard !isInteractionLocked else { pending = nil; return }
        pending = isVisible ? Pending(transition: .close, deadline: time + Self.closeDelay) : nil
    }

    mutating func toggle() {
        isVisible.toggle()
        pending = nil
    }

    mutating func close() {
        isVisible = false
        pending = nil
    }

    mutating func setInteractionLocked(_ locked: Bool) {
        isInteractionLocked = locked
        if locked { pending = nil }
    }

    mutating func cancelPending() {
        pending = nil
    }

    mutating func advance(to time: TimeInterval, insideIcon: Bool, insidePanel: Bool) {
        guard let pending, time >= pending.deadline else { return }
        self.pending = nil
        switch pending.transition {
        case .open:
            if insideIcon { isVisible = true }
        case .close:
            if !isInteractionLocked && !insideIcon && !insidePanel { isVisible = false }
        }
    }
}

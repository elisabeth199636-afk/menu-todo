import AppKit
import SwiftUI

@MainActor
final class MenuBarController: NSObject {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let panel = TodoPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                  backing: .buffered, defer: false)
    private let store: TaskStore
    private let session: TaskSession
    private var hover = HoverState()
    private var transitionTimer: Timer?
    private var dateTimer: Timer?
    private var dateRefreshCoordinator: DateRefreshCoordinator?
    private var globalClickMonitor: Any?
    private var localClickMonitor: Any?
    private var isMenuOpen = false
    private var menuTrackingDepth = 0
    private var menuObservers: [NSObjectProtocol] = []

    init(repository: TaskRepository = JSONTaskRepository.applicationRepository()) {
        store = TaskStore(repository: repository)
        session = TaskSession(store: store)
        super.init()
        session.finalizeInput = { [weak self] in
            guard let self, let editor = self.panel.firstResponder as? TaskTextView else { return }
            // Accept the currently displayed marked text before an explicit save or outside close.
            editor.unmarkText()
            self.session.updateText(editor.string)
        }
        session.interactionChanged = { [weak self] interacting in
            guard let self else { return }
            self.hover.setInteractionLocked(interacting || self.menuTrackingDepth > 0 || self.isMenuOpen)
            self.panel.allowsKeyboardFocus = self.session.draft != nil || self.session.isManagingGroups
            if !self.panel.allowsKeyboardFocus {
                self.panel.makeFirstResponder(nil)
                self.panel.resignKey()
            }
            self.synchronize()
            let point = NSEvent.mouseLocation
            if !interacting, self.panel.isVisible,
               self.iconFrame?.contains(point) != true, !self.panel.frame.contains(point) {
                self.leftRegion()
            }
        }
        configureStatusItem()
        configurePanel()
        var dateSources: [DateRefreshCoordinator.Source] = [
            (.default, .NSCalendarDayChanged),
            (.default, .NSSystemTimeZoneDidChange),
            (.default, .NSSystemClockDidChange)
        ]
        dateSources.append((NSWorkspace.shared.notificationCenter, NSWorkspace.didWakeNotification))
        dateRefreshCoordinator = DateRefreshCoordinator(sources: dateSources) { [weak self] in
            self?.dateChanged()
        }
        scheduleDateRefresh()
        for (name, delta) in [(NSMenu.didBeginTrackingNotification, 1), (NSMenu.didEndTrackingNotification, -1)] {
            let token = NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { [weak self] _ in
                let update: @MainActor () -> Void = { [weak self] in
                    guard let self else { return }
                    self.menuTrackingDepth = max(0, self.menuTrackingDepth + delta)
                    self.hover.setInteractionLocked(self.session.isInteracting || self.menuTrackingDepth > 0 || self.isMenuOpen)
                    if self.menuTrackingDepth == 0 && !self.isMenuOpen {
                        let point = NSEvent.mouseLocation
                        if self.iconFrame?.contains(point) != true && !self.panel.frame.contains(point) { self.leftRegion() }
                    }
                }
                if Thread.isMainThread { MainActor.assumeIsolated { update() } }
                else { Task { @MainActor in update() } }
            }
            menuObservers.append(token)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(screenChanged),
                                                name: NSApplication.didChangeScreenParametersNotification,
                                                object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(spaceChanged),
                                                          name: NSWorkspace.activeSpaceDidChangeNotification,
                                                          object: nil)
    }

    func stop() {
        for token in menuObservers { NotificationCenter.default.removeObserver(token) }
        menuObservers.removeAll()
        dateRefreshCoordinator?.stop()
        dateTimer?.invalidate()
        transitionTimer?.invalidate()
        transitionTimer = nil
        removeClickMonitors()
        panel.orderOut(nil)
        NSStatusBar.system.removeStatusItem(statusItem)
        NotificationCenter.default.removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }

    private func configureStatusItem() {
        guard let button = statusItem.button else { return }
        let image = NSImage(systemSymbolName: "checklist", accessibilityDescription: "Menu To-do 待办")
        image?.isTemplate = true
        button.image = image
        button.toolTip = "待办 · 移入或点击展开，右键查看更多"
        button.setAccessibilityLabel("Menu To-do 待办")
        button.target = self
        button.action = #selector(statusItemClicked)
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        let trackingView = StatusTrackingView(frame: button.bounds)
        trackingView.autoresizingMask = [.width, .height]
        trackingView.onEnter = { [weak self] in self?.enteredIcon() }
        trackingView.onExit = { [weak self] in self?.leftRegion() }
        button.addSubview(trackingView)
    }

    private func configurePanel() {
        panel.isReleasedWhenClosed = false
        panel.acceptsMouseMovedEvents = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.isMovable = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.setAccessibilityLabel("待办清单")
        let view = PanelHostingView(rootView: TodoPanelView(store: store, session: session, showMore: { [weak self] in self?.showMoreMenu() }))
        view.onEnter = { [weak self] in self?.enteredPanel() }
        view.onExit = { [weak self] in self?.leftRegion() }
        panel.contentView = view
        panel.setContentSize(NSSize(width: 320, height: 400))
    }

    private var iconFrame: NSRect? {
        guard let button = statusItem.button, let window = button.window else { return nil }
        return window.convertToScreen(button.convert(button.bounds, to: nil))
    }

    private func enteredIcon() {
        guard !isMenuOpen else { return }
        hover.enterIcon(at: ProcessInfo.processInfo.systemUptime)
        synchronize()
    }

    private func enteredPanel() {
        guard !isMenuOpen else { return }
        hover.enterPanel()
        synchronize()
    }

    private func leftRegion() {
        guard !isMenuOpen else { return }
        hover.leaveRegion(at: ProcessInfo.processInfo.systemUptime)
        synchronize()
    }

    @objc private func statusItemClicked() {
        if NSApp.currentEvent?.type == .rightMouseUp {
            showMoreMenu()
        } else if panel.isVisible {
            closePanel()
        } else {
            hover.toggle()
            synchronize()
        }
    }

    private func synchronize() {
        if hover.isVisible && !panel.isVisible {
            session.panelOpened()
            scheduleDateRefresh()
            positionPanel()
            // Hover never activates the application or takes keyboard focus.
            panel.orderFrontRegardless()
            installClickMonitors()
        } else if !hover.isVisible && panel.isVisible {
            panel.orderOut(nil)
            removeClickMonitors()
        }
        statusItem.button?.highlight(hover.isVisible)
        transitionTimer?.invalidate()
        transitionTimer = nil
        if hover.pending != nil {
            transitionTimer = Timer.scheduledTimer(withTimeInterval: 0.02, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.advanceHover() }
            }
        }
    }

    private func advanceHover() {
        let point = NSEvent.mouseLocation
        hover.advance(to: ProcessInfo.processInfo.systemUptime,
                      insideIcon: iconFrame?.contains(point) == true,
                      insidePanel: panel.isVisible && panel.frame.contains(point))
        // Keep the existing timer until a deadline has been consumed.
        if hover.pending == nil { synchronize() }
    }

    private func positionPanel() {
        guard let anchor = iconFrame else { return }
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(NSPoint(x: anchor.midX, y: anchor.midY)) })
                ?? statusItem.button?.window?.screen ?? NSScreen.main else { return }
        panel.setFrame(PanelPlacement.frame(anchor: anchor, panelSize: NSSize(width: 320, height: 400),
                                            visibleScreen: screen.visibleFrame), display: true)
    }

    func prepareForTermination() -> Bool { session.finishForClose() }

    private func closePanel() {
        guard session.finishForClose() else { return }
        hover.close()
        synchronize()
    }

    private func installClickMonitors() {
        guard globalClickMonitor == nil, localClickMonitor == nil else { return }
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .mouseMoved]) { [weak self] event in
            MainActor.assumeIsolated {
                if event.type == .mouseMoved { RowHoverView.refreshPointerLocations(); return }
                guard let self, !self.isMenuOpen, self.menuTrackingDepth == 0, !self.session.isManagingGroups else { return }
                let point = NSEvent.mouseLocation
                // The system may route status-bar mouse-down through another process.
                // Keep it for the button's mouse-up toggle instead of closing twice.
                if self.iconFrame?.contains(point) != true && !self.panel.frame.contains(point) {
                    self.closePanel()
                }
            }
        }
        localClickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .mouseMoved]) { [weak self] event in
            MainActor.assumeIsolated {
                if event.type == .mouseMoved { RowHoverView.refreshPointerLocations(); return }
                if let self, !self.isMenuOpen, self.menuTrackingDepth == 0, !self.session.isManagingGroups,
                   event.window !== self.panel, self.iconFrame?.contains(NSEvent.mouseLocation) != true {
                    self.closePanel()
                }
            }
            return event
        }
    }

    private func removeClickMonitors() {
        if let globalClickMonitor { NSEvent.removeMonitor(globalClickMonitor) }
        if let localClickMonitor { NSEvent.removeMonitor(localClickMonitor) }
        globalClickMonitor = nil
        localClickMonitor = nil
    }

    private func showMoreMenu() {
        guard session.finishForClose() else { return }
        isMenuOpen = true
        hover.cancelPending()
        synchronize()
        let menu = NSMenu()
        let manage = NSMenuItem(title: "管理分组", action: #selector(manageGroups), keyEquivalent: "")
        manage.target = self; menu.addItem(manage); menu.addItem(.separator())
        let quit = NSMenuItem(title: "退出 Menu To-do", action: #selector(quitApplication), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
        isMenuOpen = false
        hover.setInteractionLocked(session.isInteracting || menuTrackingDepth > 0)
        let point = NSEvent.mouseLocation
        if iconFrame?.contains(point) != true && (!panel.isVisible || !panel.frame.contains(point)) {
            leftRegion()
        }
    }

    private func dateChanged() {
        session.refreshDate()
        scheduleDateRefresh()
    }
    private func scheduleDateRefresh() {
        dateTimer?.invalidate()
        let interval = max(0.1, LocalDay.nextMidnight(after: Date()).timeIntervalSinceNow)
        dateTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.dateRefreshCoordinator?.requestRefresh() }
        }
        dateTimer?.tolerance = 1
    }

    @objc private func manageGroups() {
        session.beginManagingGroups()
        if session.isManagingGroups { panel.allowsKeyboardFocus = true; panel.makeKey() }
    }
    @objc private func quitApplication() { NSApp.terminate(nil) }
    @objc private func screenChanged() { if panel.isVisible { positionPanel() } }
    @objc private func spaceChanged() { closePanel() }
}

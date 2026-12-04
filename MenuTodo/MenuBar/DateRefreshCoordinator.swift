import Foundation

/// Foundation notifications may arrive on a background posting thread.
/// Never touch AppKit or ObservableObject state in that callback, and never
/// synchronously wait for the main queue while the notification is being posted.
@MainActor
final class DateRefreshCoordinator {
    typealias Source = (center: NotificationCenter, name: Notification.Name)
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var queuedRefresh: DispatchWorkItem?
    private var isStopped = false
    private let refresh: () -> Void

    init(sources: [Source], refresh: @escaping () -> Void) {
        self.refresh = refresh
        for source in sources {
            let token = source.center.addObserver(forName: source.name, object: nil, queue: nil) { [weak self] _ in
                Task { @MainActor [weak self] in self?.requestRefresh() }
            }
            observers.append((source.center, token))
        }
    }

    func requestRefresh() {
        guard !isStopped, queuedRefresh == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, !self.isStopped else { return }
                self.queuedRefresh = nil
                self.refresh()
            }
        }
        queuedRefresh = work
        DispatchQueue.main.async(execute: work)
    }

    func stop() {
        isStopped = true
        queuedRefresh?.cancel()
        queuedRefresh = nil
        for (center, token) in observers { center.removeObserver(token) }
        observers.removeAll()
    }
}

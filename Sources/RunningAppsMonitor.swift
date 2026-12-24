import AppKit

final class RunningAppsMonitor {
    // Keyed by Application.resolvedURL. Tests replace it.
    var runningByURL: [URL: NSRunningApplication] = [:]
    private var observers: [NSObjectProtocol] = []

    var onLaunch: ((URL, NSRunningApplication) -> Void)?
    var onTerminate: (() -> Void)?

    func start() {
        guard observers.isEmpty else { return }
        sync()
        let center = NSWorkspace.shared.notificationCenter
        let launchObserver = center.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let self,
                  let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  let url = app.bundleURL?.resolvingSymlinksInPath() else { return }
            self.runningByURL[url] = app
            self.onLaunch?(url, app)
        }
        let terminateObserver = center.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            self.sync()
            self.onTerminate?()
        }
        observers = [launchObserver, terminateObserver]
    }

    func stop() {
        let center = NSWorkspace.shared.notificationCenter
        for observer in observers { center.removeObserver(observer) }
        observers.removeAll()
    }

    func application(for url: URL) -> NSRunningApplication? {
        guard let running = runningByURL[url], !running.isTerminated else { return nil }
        return running
    }

    private func sync() {
        var map: [URL: NSRunningApplication] = [:]
        for app in NSWorkspace.shared.runningApplications where !app.isTerminated {
            guard let url = app.bundleURL?.resolvingSymlinksInPath() else { continue }
            map[url] = app
        }
        runningByURL = map
    }
}

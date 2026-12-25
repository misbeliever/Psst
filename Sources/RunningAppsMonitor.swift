import AppKit

final class RunningAppsMonitor {
    // Keyed by Application.resolvedURL. Tests replace it.
    var runningByURL: [URL: NSRunningApplication] = [:]
    private var observers: [NSObjectProtocol] = []

    var onLaunch: ((URL, NSRunningApplication) -> Void)?
    var onTerminate: ((URL) -> Void)?

    deinit { stop() }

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
                  app.activationPolicy != .prohibited,
                  let url = app.bundleURL?.resolvingSymlinksInPath() else { return }
            self.runningByURL[url] = app
            self.onLaunch?(url, app)
        }
        let terminateObserver = center.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let self else { return }
            let terminated = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let terminatedPID = terminated?.processIdentifier
            let matchedURLs = self.runningByURL.compactMap { url, app -> URL? in
                if app.isTerminated || (terminatedPID != nil && app.processIdentifier == terminatedPID) {
                    return url
                }
                return nil
            }
            guard !matchedURLs.isEmpty else { return }
            let survivors = NSWorkspace.shared.runningApplications.filter {
                !$0.isTerminated && $0.activationPolicy != .prohibited && $0.processIdentifier != terminatedPID
            }
            for url in matchedURLs {
                if let survivor = survivors.first(where: { $0.bundleURL?.resolvingSymlinksInPath() == url }) {
                    self.runningByURL[url] = survivor
                } else {
                    self.runningByURL.removeValue(forKey: url)
                    self.onTerminate?(url)
                }
            }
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
        for app in NSWorkspace.shared.runningApplications where !app.isTerminated && app.activationPolicy != .prohibited {
            guard let url = app.bundleURL?.resolvingSymlinksInPath() else { continue }
            map[url] = app
        }
        runningByURL = map
    }
}

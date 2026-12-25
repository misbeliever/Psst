import Foundation

/// Updates a formula install through Homebrew, only when the user asks. Psst itself never goes online.
final class HomebrewUpdate {
    enum Result: Equatable {
        case updated(URL)
        case upToDate
        case failed(String)
    }

    let installation: HomebrewInstallation
    private(set) var isRunning = false

    init(_ installation: HomebrewInstallation) { self.installation = installation }

    func start(_ done: @escaping (Result) -> Void) {
        guard !isRunning else { return }
        isRunning = true
        brew(["update"]) { [self] checkStatus, checkOutput in
            // Homebrew also fails here when only an unrelated tap is broken, so try the upgrade anyway.
            brew(["upgrade", "--formula", "psst"]) { [self] status, output in
                isRunning = false
                // The installed version decides: Homebrew can install the update and then fail to clean up.
                if let app = installation.upgradedApp {
                    done(.updated(app))
                } else if status != 0 {
                    done(.failed(Self.reason(in: output)))
                } else if checkStatus != 0 {
                    done(.failed("Homebrew couldn’t check for updates. Check your internet connection and try again.\n\n"
                                 + Self.reason(in: checkOutput)))
                } else {
                    done(.upToDate)
                }
            }
        }
    }

    /// Homebrew's own explanation, without the rest of its log.
    static func reason(in output: String) -> String {
        let lines = output.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        let line = lines.first { $0.hasPrefix("Error: ") }?.dropFirst("Error: ".count) ?? lines.last?[...]
        return line.map { String($0.prefix(300)) } ?? "Homebrew stopped without saying why."
    }

    private func brew(_ arguments: [String], done: @escaping (Int32, String) -> Void) {
        // A file, not a pipe: Homebrew must be able to finish even if Psst quits meanwhile.
        let log = FileManager.default.temporaryDirectory.appendingPathComponent("psst-update-\(UUID().uuidString).log")
        let process = Process()
        process.executableURL = installation.brew
        process.arguments = arguments
        process.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
        process.environment = ProcessInfo.processInfo.environment.merging([
            "HOMEBREW_NO_ASK": "1", "HOMEBREW_NO_AUTO_UPDATE": "1", "HOMEBREW_NO_ENV_HINTS": "1", "HOMEBREW_NO_COLOR": "1"
        ]) { _, new in new }
        process.standardInput = FileHandle.nullDevice
        process.terminationHandler = { process in
            let output = (try? Data(contentsOf: log)).map { String(decoding: $0, as: UTF8.self) } ?? ""
            try? FileManager.default.removeItem(at: log)
            DispatchQueue.main.async { done(process.terminationStatus, output) }
        }
        do {
            try Data().write(to: log)
            let handle = try FileHandle(forWritingTo: log)
            defer { try? handle.close() }
            process.standardOutput = handle
            process.standardError = handle
            try process.run()
        } catch {
            try? FileManager.default.removeItem(at: log)
            DispatchQueue.main.async { done(-1, error.localizedDescription) }
        }
    }
}

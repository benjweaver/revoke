import Foundation
import os

private let log = Logger(subsystem: "dev.benjweaver.Revoke", category: "revoke")

/// The launchd jobs behind running processes.
///
/// An agent can run without its app: T3 Code's background service is a launch agent
/// (`com.t3tools.t3code.service`) that launchd starts at login and keeps alive. Killing
/// such a process stops nothing, because launchd starts it again within seconds. The
/// job has to be taken out of launchd first. It comes back the next time you log in,
/// or when the app that owns it sets it up again; Revoke doesn't delete its file.
enum Launchd {
    private static let launchctl = "/bin/launchctl"

    /// Apps that Launch Services started are launchd jobs too, named
    /// "application.<bundle ID>.<numbers>". Those end with their process.
    private static let appPrefix = "application."

    /// The labels of the jobs launchd runs these processes for.
    static func labels(of pids: Set<pid_t>) async -> [String] {
        guard !pids.isEmpty else { return [] }
        let (status, output) = await run(["list"])
        guard status == 0 else { return [] }
        return labels(in: output, of: pids)
    }

    /// Reads `launchctl list`, whose lines are a PID or "-", the last exit status, and
    /// the label, separated by tabs.
    static func labels(in list: String, of pids: Set<pid_t>) -> [String] {
        var labels: Set<String> = []
        for line in list.split(separator: "\n") {
            let fields = line.split(separator: "\t", maxSplits: 2, omittingEmptySubsequences: false)
            guard fields.count == 3, let pid = pid_t(fields[0]), pids.contains(pid) else { continue }
            let label = String(fields[2])
            if !label.isEmpty, !label.hasPrefix(appPrefix) { labels.insert(label) }
        }
        return labels.sorted()
    }

    /// Takes the jobs out of launchd, so it doesn't start their processes again.
    static func bootOut(_ labels: [String]) async {
        guard !labels.isEmpty else { return }
        let domain = "gui/\(getuid())"
        for label in labels {
            let (status, _) = await run(["bootout", "\(domain)/\(label)"])
            // 3 is "no such process": the job went by itself in the meantime.
            if status == 0 || status == 3 {
                log.notice("Took \(label, privacy: .public) out of launchd so it isn't started again")
            } else {
                log.error("Couldn't take \(label, privacy: .public) out of launchd: launchctl exited with \(status, privacy: .public)")
            }
        }
    }

    /// Runs launchctl and returns its exit status and what it printed. The output is
    /// read as it comes, since a long list would otherwise fill the pipe and hang.
    private static func run(_ arguments: [String]) async -> (Int32, String) {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: launchctl)
                process.arguments = arguments
                let output = Pipe()
                process.standardOutput = output
                process.standardError = FileHandle.nullDevice
                do {
                    try process.run()
                } catch {
                    continuation.resume(returning: (-1, ""))
                    return
                }
                let data = output.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                continuation.resume(returning: (process.terminationStatus, String(decoding: data, as: UTF8.self)))
            }
        }
    }
}

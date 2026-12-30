import AppKit
import Darwin
import Synchronization

/// Stopping an app the way an agent can't wriggle out of: the app, its helpers, and
/// everything they started, such as the shells and tools an agent runs.
enum Processes {
    fileprivate struct Process: Sendable {
        let pid: pid_t
        let parent: pid_t
        let path: String
        let cliIDs: Set<String>
    }

    // CS_OPS_IDENTITY and CS_OPS_TEAMID from <sys/codesign.h>, which the SDK leaves out.
    private static let identityOperation: UInt32 = 11
    private static let teamIDOperation: UInt32 = 14

    /// Every process the person owns, as of one look.
    struct Listing: Sendable {
        fileprivate let processes: [Process]

        /// The known CLIs with something running, by bundle ID or `cli:` key, whether
        /// an app started it or not: `claude` in a terminal, or T3 Code's background
        /// service, which launchd runs with the app closed. macOS doesn't list either
        /// among its running apps.
        var runningCLIs: Set<String> {
            processes.reduce(into: []) { $0.formUnion($1.cliIDs) }
        }

        /// The processes that belong to each app or known CLI, by bundle ID or `cli:` key:
        /// those running from inside any installed copy of it, matching its CLI signature/path,
        /// and everything they started, at any depth. Entries with nothing running are left out.
        func pids(of keys: some Sequence<String>) -> [String: Set<pid_t>] {
            let all = processes
            let me = getpid()
            var result: [String: Set<pid_t>] = [:]
            for key in keys {
                var found: Set<pid_t> = []
                if !key.hasPrefix(AgentCLI.prefix) {
                    let roots = NSWorkspace.shared.urlsForApplications(withBundleIdentifier: key).map { $0.path + "/" }
                    found.formUnion(all.filter { process in roots.contains { process.path.hasPrefix($0) } }.map(\.pid))
                    // macOS knows which processes it started as the app, even one that has
                    // since replaced itself with another program.
                    found.formUnion(NSRunningApplication.runningApplications(withBundleIdentifier: key).map(\.processIdentifier))
                }
                found.formUnion(all.filter { $0.cliIDs.contains(key) }.map(\.pid))
                // Children whose parents are found, until nothing new turns up.
                var grew = !found.isEmpty
                while grew {
                    grew = false
                    for process in all where !found.contains(process.pid) && found.contains(process.parent) {
                        found.insert(process.pid)
                        grew = true
                    }
                }
                found.remove(me)
                if !found.isEmpty { result[key] = found }
            }
            return result
        }
    }

    /// The same, from a look at every process taken now.
    static func pids(of keys: some Sequence<String>) -> [String: Set<pid_t>] {
        listing().pids(of: keys)
    }

    static func signingInfo(of pid: pid_t) -> (identifier: String?, teamID: String?) {
        (kernelString(pid: pid, operation: identityOperation),
         kernelString(pid: pid, operation: teamIDOperation))
    }

    static func arguments(of pid: pid_t) -> [String] {
        var name: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&name, UInt32(name.count), nil, &size, nil, 0) == 0, size > MemoryLayout<Int32>.size else { return [] }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&name, UInt32(name.count), &buffer, &size, nil, 0) == 0, size > MemoryLayout<Int32>.size else { return [] }
        return AgentCLI.parseProcArgs2(Data(buffer.prefix(size)))
    }

    private static func kernelString(pid: pid_t, operation: UInt32) -> String? {
        typealias CSOps = @convention(c) (pid_t, UInt32, UnsafeMutableRawPointer?, Int) -> Int32
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "csops") else { return nil }
        var blob = [UInt8](repeating: 0, count: 1024)
        guard unsafeBitCast(symbol, to: CSOps.self)(pid, operation, &blob, blob.count) == 0 else { return nil }
        let name = blob.dropFirst(8).prefix { $0 != 0 }
        return name.isEmpty ? nil : String(decoding: name, as: UTF8.self)
    }

    /// Asks every process to stop, then forces whatever is still running after a few
    /// seconds. Returns how many were running.
    static func stop(_ pids: Set<pid_t>) async -> Int {
        let running = pids.filter { kill($0, 0) == 0 }
        // launchd starts a job it keeps alive again as soon as its process dies, so
        // those jobs are taken out of launchd too. Their labels are read while the
        // processes are still there to be found, and launchd is told at the same time
        // as the processes, since it can wait for a job's process to exit.
        let jobs = await Launchd.labels(of: running)
        async let bootedOut: Void = Launchd.bootOut(jobs)
        for pid in running { kill(pid, SIGTERM) }
        for _ in 0..<30 {
            if !running.contains(where: isAlive) { break }
            try? await Task.sleep(for: .milliseconds(100))
        }
        for pid in running where isAlive(pid) { kill(pid, SIGKILL) }
        await bootedOut
        return running.count
    }

    /// Alive and not a zombie waiting for its parent.
    private static func isAlive(_ pid: pid_t) -> Bool {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return false }
        return info.pbi_status != SZOMB
    }

    /// What Revoke worked out about a process, kept between looks. Reading a process's
    /// path and signature and matching them costs far more than asking whether it's
    /// still the same program, and nearly every process is, from one look to the next.
    private struct Known: Sendable {
        /// The kernel's count of the programs started in this process ID's place, which
        /// goes up when a process replaces itself with another program.
        let version: Int32
        let path: String
        let cliIDs: Set<String>
    }

    private static let known = Mutex<[pid_t: Known]>([:])

    // PROC_PIDUNIQIDENTIFIERINFO from XNU's bsd/sys/proc_info_private.h, which the SDK
    // leaves out: p_idversion follows the 16-byte UUID and two 64-bit unique IDs.
    private static let uniqueIdentifierInfo: Int32 = 17
    private static let uniqueIdentifierInfoSize = 56

    private static func programVersion(of pid: pid_t) -> Int32? {
        var info = [UInt8](repeating: 0, count: uniqueIdentifierInfoSize)
        guard proc_pidinfo(pid, uniqueIdentifierInfo, 0, &info, Int32(info.count)) == Int32(info.count) else { return nil }
        return info.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 32, as: Int32.self) }
    }

    /// Looks at every process the person owns. Safe to call from any thread.
    static func listing() -> Listing {
        // Room for processes started between the two calls.
        var pids = [pid_t](repeating: 0, count: Int(proc_listallpids(nil, 0)) + 64)
        let count = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        guard count > 0 else { return Listing(processes: []) }
        let before = known.withLock { $0 }
        var after: [pid_t: Known] = [:]
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        let processes: [Process] = pids.prefix(Int(count)).compactMap { pid in
            guard pid > 0 else { return nil }
            var info = proc_bsdinfo()
            let size = Int32(MemoryLayout<proc_bsdinfo>.size)
            guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size,
                  info.pbi_uid == getuid() else { return nil }
            let version = programVersion(of: pid)
            if let version, let seen = before[pid], seen.version == version {
                after[pid] = seen
                return Process(pid: pid, parent: pid_t(info.pbi_ppid), path: seen.path, cliIDs: seen.cliIDs)
            }
            let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
            let path = length > 0 ? String(decoding: buffer.prefix(Int(length)).map { UInt8(bitPattern: $0) }, as: UTF8.self) : ""
            let signing = signingInfo(of: pid)
            let args = AgentCLI.isInterpreter(executablePath: path) ? arguments(of: pid) : []
            let cliIDs = AgentCLI.matchIDs(signingID: signing.identifier, teamID: signing.teamID, path: path, arguments: args)
            // Kept only if the process was the same program throughout the reading.
            if let version, programVersion(of: pid) == version {
                after[pid] = Known(version: version, path: path, cliIDs: cliIDs)
            }
            return Process(pid: pid, parent: pid_t(info.pbi_ppid), path: path, cliIDs: cliIDs)
        }
        known.withLock { $0 = after }
        return Listing(processes: processes)
    }

    /// The process's executable, for naming what opened a link.
    static func path(of pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        return length > 0 ? String(decoding: buffer.prefix(Int(length)).map { UInt8(bitPattern: $0) }, as: UTF8.self) : nil
    }

    static func parent(of pid: pid_t) -> pid_t? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
        return pid_t(info.pbi_ppid)
    }
}

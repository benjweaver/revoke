import Foundation
import os
import Synchronization

/// The list of blocked apps, and the XPC service the Revoke app changes it through.
///
/// The list is saved, so blocks hold from the moment the filter starts, before
/// the app has opened, and across restarts. It's saved as root, where the person's
/// account (and an agent running as them) can't change it, so it's the one that
/// counts: the app reads it from here rather than sending its own.
// Unchecked because NSXPCListener isn't Sendable. The listener is only touched in
// start(), which the system calls one at a time, and the lists sit behind a Mutex.
final class ControlService: NSObject, NSXPCListenerDelegate, FilterControl, @unchecked Sendable {
    private static let key = "blocked"
    private static let allowedKey = "allowedUntil"
    /// The longest a block can be lifted for a while, in minutes.
    private static let maxMinutes = 240

    private struct Lists {
        var blocked: Set<String>
        /// Blocked apps let through for now, and when each block comes back. The filter
        /// keeps the time itself, so the block returns even if the app has quit.
        var allowedUntil: [String: Date]

        /// The apps blocked at this moment: the list, less those let through for now.
        func inForce(at now: Date) -> Set<String> {
            blocked.filter { (allowedUntil[$0] ?? .distantPast) <= now }
        }
    }

    private let defaults: UserDefaults
    private let currentDate: @Sendable () -> Date
    private let lists: Mutex<Lists>
    private static let limitedKey = "limited"
    private static let openKey = "openUntil"

    /// Apps kept to their model provider's hosts on the internet.
    private struct Limits {
        /// The hosts each limited app may still reach, by its signing identifier.
        var hosts: [String: [String]]
        /// Limited apps given the whole internet for now, and when each limit comes back.
        var openUntil: [String: Date]

        func inForce(at now: Date) -> [String: [String]] {
            hosts.filter { (openUntil[$0.key] ?? .distantPast) <= now }
        }
    }

    private let limits: Mutex<Limits>

    init(defaults: UserDefaults = .standard, currentDate: @escaping @Sendable () -> Date = Date.init) {
        self.currentDate = currentDate
        self.defaults = defaults
        lists = Mutex(Lists(
            blocked: Set(defaults.stringArray(forKey: Self.key) ?? []),
            allowedUntil: defaults.dictionary(forKey: Self.allowedKey) as? [String: Date] ?? [:]))
        limits = Mutex(Limits(
            hosts: defaults.dictionary(forKey: Self.limitedKey) as? [String: [String]] ?? [:],
            openUntil: defaults.dictionary(forKey: Self.openKey) as? [String: Date] ?? [:]))
        super.init()
    }

    /// Called when the first app is limited or the last one isn't any more, since the
    /// filter then starts or stops looking at connections to the internet. Set once,
    /// before `start`.
    nonisolated(unsafe) var onLimitsChange: (@Sendable () -> Void)?
    /// Made anew each time the filter starts. A listener that failed to open, as one
    /// does when a newer filter starts while the one it replaces still holds the
    /// service's name, never recovers, and nothing reports that it failed.
    nonisolated(unsafe) private var listener: NSXPCListener?
    private let log = Logger(subsystem: "dev.benjweaver.Revoke.Filter", category: "control")

    func start() {
        listener?.invalidate()
        let listener = NSXPCListener(machServiceName: FilterIdentity.machService)
        listener.delegate = self
        listener.resume()
        self.listener = listener
    }

    var isEmpty: Bool { lists.withLock { $0.blocked.isEmpty } }

    func blocks(any identifiers: Set<String>) -> Bool {
        lists.withLock { !$0.inForce(at: currentDate()).isDisjoint(with: identifiers) }
    }

    /// Whether any app is limited, now or once its time with the whole internet is up.
    var hasLimits: Bool { limits.withLock { !$0.hosts.isEmpty } }

    /// The hosts these apps may reach on the internet, when one of them is limited
    /// right now, or nil when none is. Limits add up: a connection that belongs to two
    /// limited apps may only go where both may.
    func internetHosts(for identifiers: Set<String>) -> [String]? {
        limits.withLock { limits in
            let lists = limits.inForce(at: currentDate()).filter { identifiers.contains($0.key) }.map { Set($0.value) }
            guard var allowed = lists.first else { return nil }
            for list in lists.dropFirst() { allowed.formIntersection(list) }
            return allowed.sorted()
        }
    }

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        // Messages from anything but Revoke are refused before they reach the list.
        connection.setCodeSigningRequirement(FilterIdentity.client)
        connection.exportedInterface = NSXPCInterface(with: FilterControl.self)
        connection.exportedObject = self
        connection.resume()
        return true
    }

    func getBlocked(reply: @escaping @Sendable ([String]) -> Void) {
        reply(change { _ in })
    }

    func block(_ identifiers: [String], reply: @escaping @Sendable ([String]) -> Void) {
        let list = change {
            $0.blocked.formUnion(identifiers)
            // Blocking again ends a block lifted for a while.
            for identifier in identifiers { $0.allowedUntil[identifier] = nil }
        }
        log.notice("Blocking the local network for \(identifiers.sorted(), privacy: .public)")
        reply(list)
    }

    func unblock(_ identifiers: [String], reply: @escaping @Sendable ([String]) -> Void) {
        let list = change {
            $0.blocked.subtract(identifiers)
            for identifier in identifiers { $0.allowedUntil[identifier] = nil }
        }
        log.notice("Stopped blocking the local network for \(identifiers.sorted(), privacy: .public)")
        reply(list)
    }

    func allow(_ identifiers: [String], minutes: Int, reply: @escaping @Sendable ([String]) -> Void) {
        let minutes = min(max(minutes, 1), Self.maxMinutes)
        let until = currentDate().addingTimeInterval(TimeInterval(minutes * 60))
        let list = change { lists in
            for identifier in identifiers where lists.blocked.contains(identifier) { lists.allowedUntil[identifier] = until }
        }
        log.notice("Letting \(identifiers.sorted(), privacy: .public) reach the local network for \(minutes, privacy: .public) minutes")
        reply(list)
    }

    func getLimited(reply: @escaping @Sendable ([String]) -> Void) {
        reply(changeLimits { _ in })
    }

    func limitInternet(_ identifiers: [String], hosts: [String], reply: @escaping @Sendable ([String]) -> Void) {
        // Tidied here too, so nothing broader than a domain gets in whatever was sent.
        let hosts = hosts.compactMap(InternetHosts.normalized).sorted()
        let list = changeLimits { limits in
            for identifier in identifiers {
                limits.hosts[identifier] = hosts
                limits.openUntil[identifier] = nil
            }
        }
        log.notice("Keeping \(identifiers.sorted(), privacy: .public) to \(hosts, privacy: .public) on the internet")
        reply(list)
    }

    func unlimitInternet(_ identifiers: [String], reply: @escaping @Sendable ([String]) -> Void) {
        let list = changeLimits { limits in
            for identifier in identifiers {
                limits.hosts[identifier] = nil
                limits.openUntil[identifier] = nil
            }
        }
        log.notice("Stopped limiting the internet for \(identifiers.sorted(), privacy: .public)")
        reply(list)
    }

    func allowInternet(_ identifiers: [String], minutes: Int, reply: @escaping @Sendable ([String]) -> Void) {
        let minutes = min(max(minutes, 1), Self.maxMinutes)
        let until = currentDate().addingTimeInterval(TimeInterval(minutes * 60))
        let list = changeLimits { limits in
            for identifier in identifiers where limits.hosts[identifier] != nil { limits.openUntil[identifier] = until }
        }
        log.notice("Letting \(identifiers.sorted(), privacy: .public) reach the whole internet for \(minutes, privacy: .public) minutes")
        reply(list)
    }

    func getAllowances(reply: @escaping @Sendable ([String: Date], [String: Date]) -> Void) {
        let now = currentDate()
        let local = lists.withLock { lists in
            lists.allowedUntil.filter { $0.value > now && lists.blocked.contains($0.key) }
        }
        let internet = limits.withLock { limits in
            limits.openUntil.filter { $0.value > now && limits.hosts[$0.key] != nil }
        }
        reply(local, internet)
    }

    /// Changes the limits and saves them. Returns the apps limited at this moment.
    private func changeLimits(_ body: (inout Limits) -> Void) -> [String] {
        let (list, flipped) = limits.withLock { limits in
            let before = limits.hosts
            let beforeOpen = limits.openUntil
            body(&limits)
            let now = currentDate()
            limits.openUntil = limits.openUntil.filter { $0.value > now && limits.hosts[$0.key] != nil }
            if before != limits.hosts || beforeOpen != limits.openUntil {
                defaults.set(limits.hosts, forKey: Self.limitedKey)
                defaults.set(limits.openUntil, forKey: Self.openKey)
            }
            return (limits.inForce(at: now).keys.sorted(), before.isEmpty != limits.hosts.isEmpty)
        }
        if flipped { onLimitsChange?() }
        return list
    }

    /// Changes the lists and saves them, under the lock so two changes can't cross.
    /// Returns the apps blocked at this moment.
    private func change(_ body: (inout Lists) -> Void) -> [String] {
        lists.withLock { lists in
            let before = (lists.blocked, lists.allowedUntil)
            body(&lists)
            let now = currentDate()
            // Times that have passed, or belong to apps no longer blocked, are done with.
            lists.allowedUntil = lists.allowedUntil.filter { $0.value > now && lists.blocked.contains($0.key) }
            if before != (lists.blocked, lists.allowedUntil) {
                defaults.set(lists.blocked.sorted(), forKey: Self.key)
                defaults.set(lists.allowedUntil, forKey: Self.allowedKey)
            }
            return lists.inForce(at: now).sorted()
        }
    }
}

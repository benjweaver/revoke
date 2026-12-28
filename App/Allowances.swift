import Foundation

/// Access the person gave for a while in the panel or a prompt, by
/// bundle ID. The network filter keeps the times and takes the access back itself;
/// this is the panel's copy, so a switch that's on for now doesn't look like one
/// that's simply on.
struct Allowances: Equatable, Sendable {
    /// Blocked apps let onto the local network for now.
    var localNetwork: [String: Date] = [:]
    /// Limited apps given the whole internet for now.
    var internet: [String: Date] = [:]

    var isEmpty: Bool { localNetwork.isEmpty && internet.isEmpty }

    /// Only the filter can enforce a network timer. In particular, lifting a
    /// local block won't help if the system's own switch is off.
    static func availableTimers(for client: Client, filterIsOn: Bool, localBlocked: Bool,
                                localAccess: Access?, internetLimited: Bool) -> [Pane] {
        guard filterIsOn, client.filterKey != nil else { return [] }
        var result: [Pane] = []
        if localBlocked && localAccess != .denied { result.append(.localNetwork) }
        if internetLimited { result.append(.internet) }
        return result
    }

    /// What switching Local Network on for these blocked apps does to each. An app with a
    /// timer in its profile gets that long, but only once macOS's own switch is on: a
    /// timer that ran out behind it would give the app nothing.
    static func liftingLocalNetwork(_ blocked: [String], minutes: (String) -> Int?, access: (String) -> Access?)
        -> (timed: [(id: String, minutes: Int)], ongoing: [String], needSettings: [String]) {
        var timed: [(id: String, minutes: Int)] = []
        var ongoing: [String] = []
        var needSettings: [String] = []
        for id in blocked {
            guard let minutes = minutes(id) else { ongoing.append(id); continue }
            if access(id) == .denied { needSettings.append(id) } else { timed.append((id, minutes)) }
        }
        return (timed, ongoing, needSettings)
    }

    /// How long to wait before asking a filter that didn't answer again: 5 seconds,
    /// then twice as long each time, up to 5 minutes.
    static func retryDelay(misses: Int) -> TimeInterval {
        min(300, 5 * pow(2, Double(max(1, misses) - 1)))
    }

    /// A quit app may be absent from every macOS list while its timer runs.
    /// The filter omits temporarily allowed apps from its effective blocklists.
    func clients(blocked: Set<String>, limited: Set<String>) -> Set<Client> {
        Set(blocked.union(limited).union(localNetwork.keys).union(internet.keys).map(Client.init(key:)))
    }

    /// The first one to end, which is when the panel has to look again.
    var nextEnd: Date? { (Array(localNetwork.values) + Array(internet.values)).min() }

    /// Without the ones that have ended.
    func inForce(at now: Date) -> Allowances {
        Allowances(localNetwork: localNetwork.filter { $0.value > now }, internet: internet.filter { $0.value > now })
    }

    /// What to show after asking the filter again: its answer, or, when it didn't
    /// answer, what it said before. A filter that's restarting misses a question, and
    /// the access it gave for a while is still on, so the panel goes on saying so.
    func replaced(by answer: Allowances?, at now: Date) -> Allowances {
        (answer ?? self).inForce(at: now)
    }

    func deadline(_ pane: Pane, id: String) -> Date? {
        switch pane {
        case .localNetwork: localNetwork[id]
        case .internet: internet[id]
        default: nil
        }
    }

    /// A stale panel must never extend or promote an expired or replaced timer.
    func matches(_ pane: Pane, id: String, end: Date, now: Date) -> Bool {
        end > now && deadline(pane, id: id) == end
    }

    /// Whole minutes left, rounded up so the last minute reads "1" and never "0".
    static func minutesLeft(until end: Date, now: Date) -> Int {
        max(1, Int((end.timeIntervalSince(now) / 60).rounded(.up)))
    }

    /// The time left, short enough to sit inside a switch: "38m", then "1h33" from an
    /// hour up, so it reads the same way as "1 hour 33 minutes" in the list above the
    /// grid. The exact end time is in that list and the tooltip.
    static func compact(minutes: Int) -> String {
        guard minutes >= 60 else { return "\(minutes)m" }
        let rest = minutes % 60
        return rest == 0 ? "\(minutes / 60)h" : "\(minutes / 60)h\(rest < 10 ? "0" : "")\(rest)"
    }

    /// One short sentence for the panel's title line and the menu bar lock, from the
    /// names of the watched apps each thing is true of. "Locked down" is only said
    /// when nothing is on for now either: the panel lists that access right under
    /// this line, and the two read as a contradiction. It's here, apart from the
    /// model, so the tests can reach it.
    static func status(canReadTCC: Bool, exposed: [String], running: [String], onForNow: [String]) -> String {
        guard canReadTCC else { return "Some macOS permissions are hidden" }
        if !exposed.isEmpty {
            return "\(exposed.formatted(.list(type: .and))) \(exposed.count == 1 ? "has" : "have") access"
        }
        let running = Set(running).sorted()
        if !running.isEmpty { return "\(running.formatted(.list(type: .and))) \(running.count == 1 ? "is" : "are") running" }
        let onForNow = Set(onForNow).sorted()
        if !onForNow.isEmpty {
            return "\(onForNow.formatted(.list(type: .and))) \(onForNow.count == 1 ? "has" : "have") access for now"
        }
        return "Watched apps are locked down"
    }

    /// "38 minutes", "1 minute", "2 hours 5 minutes".
    static func spoken(minutes: Int) -> String {
        let (hours, rest) = (minutes / 60, minutes % 60)
        var parts: [String] = []
        if hours > 0 { parts.append(hours == 1 ? "1 hour" : "\(hours) hours") }
        if rest > 0 || hours == 0 { parts.append(rest == 1 ? "1 minute" : "\(rest) minutes") }
        return parts.joined(separator: " ")
    }
}

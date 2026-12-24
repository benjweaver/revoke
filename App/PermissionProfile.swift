import Foundation

/// Only overrides live here. The defaults shown in the editor follow Settings
/// until the person makes an explicit choice for this bundle ID.
struct PermissionProfile: Codable, Equatable {
    var revokeOnQuit: Bool?
    var revokeOnSleepOrLock: Bool?
    var revokeLimitsInternet: Bool?
    /// nil inherits the global setting, zero explicitly disables the limit.
    var limitMinutes: Int?
    /// nil keeps the usual untimed switch and the requested number of minutes.
    var localNetworkMinutes: Int?
    var internetMinutes: Int?

    func networkMinutes(_ pane: Pane) -> Int? {
        switch pane {
        case .localNetwork: localNetworkMinutes
        case .internet: internetMinutes
        default: nil
        }
    }

    var validated: Self {
        var copy = self
        // An out-of-range timer must not turn a timed switch into ongoing access.
        func valid(_ minutes: Int) -> Int { min(max(1, minutes), AccessRequest.maxMinutes) }
        if let limitMinutes, limitMinutes != 0 { copy.limitMinutes = valid(limitMinutes) }
        copy.localNetworkMinutes = localNetworkMinutes.map(valid)
        copy.internetMinutes = internetMinutes.map(valid)
        return copy
    }
}

struct AccessLimit: Equatable {
    let minutes: Int
    let start: Date

    func deadline(since date: Date) -> Date {
        max(date, start).addingTimeInterval(TimeInterval(minutes * 60))
    }

    /// The panel shows the first revocation, including the running-time
    /// limit for access without a grant date.
    func nextDeadline(entries: [Pane: Entry], seenRunning: Date?) -> Date? {
        var dates = Pane.allCases.filter { $0.tccService != nil }.compactMap { deadline(for: entries[$0]) }
        if let seenRunning { dates.append(deadline(since: seenRunning)) }
        return dates.min()
    }

    func deadline(for entry: Entry?) -> Date? {
        guard let entry, entry.access == .allowed, let since = entry.since else { return nil }
        return deadline(since: since)
    }
}

enum RevocationTrigger {
    case manual
    case quit(vendor: String)
    case sleepOrLock
}

/// Presentation state for the Settings sheet. Keep the selected app stable
/// while the lists of running and watched apps change underneath it.
struct ProfileTarget: Identifiable {
    let id: String
}

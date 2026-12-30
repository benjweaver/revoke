import AppKit
import Combine
import notify
import os

private let log = Logger(subsystem: "dev.benjweaver.Revoke", category: "revoke")

/// One app's line in the panel.
struct Row: Identifiable {
    let client: Client
    let name: String
    let icon: NSImage
    let entries: [Pane: Entry]
    /// When the time limit will revoke this app's access.
    let deadline: Date?
    /// Revoke's network filter is keeping the app off the local network, whatever
    /// macOS's own Local Network switch says.
    let isBlockedFromLocalNetwork: Bool
    /// Revoke's network filter is keeping the app to its model provider's hosts.
    let isInternetLimited: Bool
    /// The network filter is on, so Revoke can block the local network itself.
    let canBlockLocalNetwork: Bool
    /// The app, its helpers, or something they started is running.
    let isRunning: Bool
    /// When the local network or the whole internet, given for a while, ends.
    var localNetworkUntil: Date?
    var internetUntil: Date?

    var id: Client { client }

    var availableTimers: [Pane] {
        Allowances.availableTimers(for: client, filterIsOn: canBlockLocalNetwork,
                                   localBlocked: isBlockedFromLocalNetwork, localAccess: entries[.localNetwork]?.access,
                                   internetLimited: isInternetLimited)
    }

    /// When this access ends, if it's on only for now.
    func allowedUntil(_ pane: Pane) -> Date? {
        switch pane {
        case .localNetwork: localNetworkUntil
        case .internet: internetUntil
        default: nil
        }
    }

    func isAllowed(_ pane: Pane) -> Bool {
        if pane == .running { return isRunning }
        if pane == .localNetwork && isBlockedFromLocalNetwork { return false }
        // An app or CLI macOS has no Local Network entry for was never asked, or isn't one
        // macOS asks: it reaches the network all the same, and Revoke can block it.
        if pane == .localNetwork && canBlockLocalNetwork && client.filterKey != nil && entries[pane] == nil { return true }
        // The whole internet is what an app has unless Revoke limits it.
        if pane == .internet { return !isInternetLimited }
        return entries[pane]?.access == .allowed
    }

    /// Whether the app has any access switch on that Revoke can turn off.
    func hasAccess(filterIsOn: Bool) -> Bool {
        Pane.hasRevocableAccess(
            client, entries: entries, isBlockedFromLocalNetwork: isBlockedFromLocalNetwork, filterIsOn: filterIsOn)
    }
}

struct Activity {
    let date = Date()
    let text: String
    let isError: Bool
}

/// What the privacy lists say right now, and everything that revokes access.
@MainActor
final class AccessModel: ObservableObject {
    @Published private(set) var snapshot = Snapshot()
    /// Said through VoiceOver as it changes: the panel shows it in a line at the
    /// bottom, far from the switch that was pressed, and nothing else says a revoke
    /// finished or failed.
    @Published private(set) var lastActivity: Activity? {
        didSet {
            guard let lastActivity else { return }
            Announcement.post(lastActivity.isError ? "Failed: \(lastActivity.text)" : lastActivity.text,
                              isUrgent: lastActivity.isError)
        }
    }
    @Published private(set) var isRevoking = false
    /// Bundle IDs of the apps running now, so the lock and the panel's dots follow
    /// apps as they launch and quit, even while the panel is open.
    @Published private(set) var runningIDs = Set<String>()
    /// The same, with helpers counted as the app they're inside, so the status says
    /// "Claude is running" rather than "Claude and Claude Helper are running".
    @Published private(set) var runningAppIDs = Set<String>()

    /// Called when System Settings has been opened for the person to grant something.
    var onGrantNeeded: ((Client, Pane) -> Void)?
    /// Access that's on only for now, as the filter last reported it.
    @Published private(set) var allowances = Allowances()
    /// The time the panel counts minutes from. It moves while something is on for now.
    @Published private(set) var clock = Date()
    private var allowanceTimer: Timer?
    /// How many times in a row the filter hasn't said what's on for now.
    private var missedAnswers = 0

    @Published var profileTarget: ProfileTarget?
    private let settings: Settings
    let filter: NetworkFilter
    private var notifyToken = NOTIFY_TOKEN_INVALID
    private var deadlineTimer: Timer?
    /// When Revoke first saw each app running, by bundle ID, since the time limit last
    /// reset what Revoke can't see. Kept in memory only.
    private var seenRunning: [String: Date] = [:]
    /// Apps whose last time-limit revocation left something past due, by bundle ID,
    /// and when to try them again.
    private var limitRetry: [String: Date] = [:]
    private static let limitRetryDelay: TimeInterval = 5 * 60
    /// Revocations run one at a time, in the order they were asked for.
    private var queue: Task<Void, Never>?
    private var pending = 0
    private var runningApps: AnyCancellable?
    /// Watched apps with something running, by bundle ID, for Stop App.
    @Published private(set) var stoppableIDs = Set<String>()
    /// Known CLIs with something running, by bundle ID or `cli:` key, in an app or not.
    /// macOS only reports apps, so this is how Revoke knows `claude` is running in a
    /// terminal, or T3 Code's background service with T3 Code closed.
    @Published private(set) var runningCLIIDs = Set<String>()
    /// Looks for those while the panel is closed too.
    private var cliTimer: Timer?
    private var isLookingForCLIs = false
    private static let cliInterval: TimeInterval = 5
    /// Checks that apps haven't taken their links back from Revoke.
    private var linkTimer: Timer?
    /// Whether keepLinksBlocked has looked once since launch. Links an app took while
    /// Revoke wasn't running are already in the first snapshot, so they never show up
    /// as a change.
    private var checkedLinks = false

    init(settings: Settings, filter: NetworkFilter) {
        self.settings = settings
        self.filter = filter
        // Whenever the filter switches on, the panel shows the filter's own list. It's
        // never sent back, so a list edited in Revoke's settings can't lift a block.
        filter.onReady = { [weak self] in self?.readFilterBlocklist() }
        // tccd posts this whenever any app's access changes, in either database.
        notify_register_dispatch("com.apple.tcc.access.changed", &notifyToken, .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        settings.onChange = { [weak self] in self?.refresh() }
        // KVO reports the list after it changes, so an app that just quit is gone.
        runningApps = NSWorkspace.shared.publisher(for: \.runningApplications, options: [.initial, .new])
            .receive(on: DispatchQueue.main)
            .sink { [weak self] apps in
                let ids = Set(apps.compactMap(\.bundleIdentifier))
                var appIDs = Set(apps.compactMap { Self.containingAppID($0) ?? $0.bundleIdentifier })
                if ids.contains(AppInfo.skydive) { appIDs.insert(AppInfo.skydive) }
                if ids != self?.runningIDs { self?.runningIDs = ids }
                if appIDs != self?.runningAppIDs { self?.runningAppIDs = appIDs }
                self?.noteRunning(appIDs)
            }
        // Apps make themselves their links' handler again (ChatGPT each time it starts,
        // Claude Code daily), so look every couple of seconds while Revoke stands in.
        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.settings.linksBlocked.isEmpty, self.pending == 0 else { return }
                self.keepLinksBlocked()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        linkTimer = timer
        // A CLI or a background service starts without telling anyone, so look every
        // few seconds: the lock opens for it and its time limit starts counting, panel
        // open or not.
        let cliTimer = Timer(timeInterval: Self.cliInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.lookForCLIs() }
        }
        cliTimer.tolerance = 1
        RunLoop.main.add(cliTimer, forMode: .common)
        self.cliTimer = cliTimer
        Self.adoptLinks(settings: settings)
        refresh()
        refreshRunning()
    }

    func refresh() {
        var next = Snapshot()
        if let rows = TCCDatabase.read() {
            next.canReadTCC = true
            for (client, pane, entry) in rows { next.add(entry, for: Self.canonicalClient(client), pane) }
        }
        if let decisions = LocalNetworkStore.read() {
            next.canReadLocalNetwork = true
            for (client, access) in decisions {
                next.add(Entry(access: access), for: Self.canonicalClient(client), .localNetwork)
            }
        }
        // Skydive can need its own network rules before it asks for screen access.
        let skydive = Client.bundle(AppInfo.skydive)
        if next.entries[skydive] == nil, AppInfo.isInstalled(skydive) { next.entries[skydive] = [:] }
        for cli in AgentCLI.listed {
            let client = Client(key: cli.id)
            if next.entries[client] == nil, AppInfo.isInstalled(client) { next.entries[client] = [:] }
        }
        // Profiles stay editable after an app quits, even with no privacy entries.
        for client in settings.profiledClients where next.entries[client] == nil && AppInfo.isInstalled(client) {
            next.entries[client] = [:]
        }
        next.links = readLinks(known: next.entries.keys)
        for (client, links) in next.links {
            next.entries[client, default: [:]][.links] = Entry(access: links.open.isEmpty ? .denied : .allowed)
        }
        if next != snapshot { snapshot = next }
        enforceTimeLimit()
    }

    private static func canonicalClient(_ client: Client) -> Client {
        guard case .path(let path) = client, let key = AgentCLI.canonicalKey(forPath: path) else { return client }
        return Client(key: key)
    }

    /// Looks for the watched apps and CLIs that have something running, for Stop App. That takes
    /// a look at every process, so it's done when the panel opens rather than each refresh.
    func refreshRunning() {
        let processes = Processes.listing()
        let stoppable = Set(processes.pids(of: watchedFilterKeys).keys)
        if stoppable != stoppableIDs { stoppableIDs = stoppable }
        noteRunningCLIs(processes.runningCLIs)
        noteRunning(stoppable)
    }

    /// Looks for known CLIs running, off the main thread, since nothing announces them.
    private func lookForCLIs() {
        guard !isLookingForCLIs else { return }
        isLookingForCLIs = true
        Task.detached(priority: .utility) { [weak self] in
            let running = Processes.listing().runningCLIs
            await MainActor.run {
                guard let self else { return }
                self.isLookingForCLIs = false
                self.noteRunningCLIs(running)
            }
        }
    }

    private func noteRunningCLIs(_ running: Set<String>) {
        let ended = runningCLIIDs.subtracting(running)
        if running != runningCLIIDs { runningCLIIDs = running }
        let isWatched = { [settings] (id: String) in settings.isWatched(Client(key: id)) }
        noteRunning(running.filter(isWatched))
        cliDidStop(ended.filter(isWatched), running: running.filter(isWatched))
    }

    /// A known CLI or background service stopped running, which nothing announces the
    /// way macOS announces an app quitting. It counts as its developer quitting, as in
    /// `appDidQuit`, once none of that developer's CLIs are running and none of their
    /// apps are open.
    private func cliDidStop(_ ended: Set<String>, running: Set<String>) {
        guard !ended.isEmpty else { return }
        let open = Set(NSWorkspace.shared.runningApplications.compactMap { app -> String? in
            guard app.activationPolicy == .regular, let id = app.bundleIdentifier else { return nil }
            let client = Client.bundle(id)
            return settings.isWatched(client) ? client.vendor : nil
        })
        for stop in Client.vendorsThatStopped(ended: ended, running: running, openAppVendors: open) {
            revokeWatched(trigger: .quit(vendor: stop.vendor),
                          reason: "\(AppInfo.name(Client(key: stop.id))) stopped running")
        }
    }

    /// Each app's links: the ones other apps can open it with, and the ones Revoke
    /// stands in for. Apps are looked for among those in the privacy lists, watched by
    /// choice or by default, running, or that Revoke holds links for.
    private func readLinks(known: some Sequence<Client>) -> [Client: AppLinks] {
        var ids = Set(known.compactMap(\.bundleID))
        ids.formUnion(settings.addedClients.compactMap(\.bundleID))
        ids.formUnion(runningAppIDs.filter { settings.isWatched(.bundle($0)) })
        ids.formUnion(settings.linksBlocked)
        ids.formUnion(settings.linkOwners.values.map(\.bundleID))
        ids.formUnion(AppInfo.knownLinkApps)
        let me = Bundle.main.bundleIdentifier
        var result: [Client: AppLinks] = [:]
        for id in ids {
            guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { continue }
            var links = AppLinks()
            for link in AppInfo.declaredLinks(app) {
                guard let handler = Links.handler(for: link), let handlerID = Links.bundleID(ofAppAt: handler) else { continue }
                if handlerID == id {
                    links.open.append(link)
                } else if handlerID == me, settings.linkOwners[link]?.bundleID == id {
                    links.guarded.append(link)
                }
            }
            if links.isEmpty { continue }
            let client = Client.bundle(AppInfo.linkClient(id))
            result[client, default: AppLinks()].merge(links)
        }
        return result
    }

    /// Keep apps with network rules available even after they quit, including
    /// when Revoke can't read the system privacy list.
    private var networkClients: Set<Client> {
        guard filter.isOn else { return [] }
        return allowances.clients(blocked: settings.localNetworkBlocked, limited: settings.internetLimited)
            .filter(AppInfo.isInstalled)
    }

    /// Every watched app or known CLI, by bundle ID or `cli:` key, running or in a list.
    private var watchedFilterKeys: [String] {
        Set(snapshot.entries.keys)
            .union(settings.addedClients)
            .union(networkClients)
            .union(runningAppIDs.map(Client.init(key:)))
            .union(AgentCLI.all.map { Client(key: $0.id) })
            .filter(settings.isWatched)
            .compactMap(\.filterKey)
    }

    // MARK: - Reading

    /// Installed watched apps in any list, or other apps that have Device Control or
    /// Screen Recording, sorted by name. Apps that only use the local network aren't
    /// a worry worth a row unless they're watched.
    func rows(watched: Bool) -> [Row] {
        var all = snapshot.entries
        if watched {
            for client in networkClients.union(settings.addedClients) where all[client] == nil { all[client] = [:] }
            for id in runningAppIDs.union(stoppableIDs) {
                let client = Client(key: id)
                if all[client] == nil && settings.isWatched(client) { all[client] = [:] }
            }
        }
        return makeRows(all.filter { client, entries in
            guard settings.isWatched(client) == watched, !isMissing(client), !isHidden(client) else { return false }
            if !watched && settings.hidden.contains(client.key) { return false }
            return watched || Pane.control.contains { entries[$0]?.access == .allowed }
        })
    }

    /// Deleted apps whose privacy entries stayed behind. macOS keeps them when an app
    /// is deleted, or replaced by one with a new bundle ID.
    var leftoverRows: [Row] {
        makeRows(snapshot.entries.filter { client, entries in
            client.bundleID != nil && isMissing(client) && entries.keys.contains { $0.tccService != nil }
        })
    }

    /// A deleted app, whose entries can go. Parts of macOS can't be found the way
    /// apps can (the Screen Sharing agent is a plain bundle Launch Services doesn't
    /// list), so they never count: macOS grants their access again on its own.
    func isMissing(_ client: Client) -> Bool {
        switch client {
        case .bundle:
            !AppInfo.isInstalled(client) && !isAppleSystem(client)
        case .cli(let id):
            !AppInfo.isInstalled(client) && !stoppableIDs.contains(id) && !networkClients.contains(client)
        case .path:
            false
        }
    }

    /// Parts of macOS that aren't apps, which System Settings doesn't list either, and
    /// Revoke itself and its network filter: the access it needs isn't a choice to make here.
    private func isHidden(_ client: Client) -> Bool {
        isRevoke(client) || isAppleSystem(client) && !AppInfo.isInstalled(client)
    }

    private func isRevoke(_ client: Client) -> Bool {
        guard let id = client.bundleID, let me = Bundle.main.bundleIdentifier else { return false }
        return id == me || id.hasPrefix(me + ".")
    }

    private func isAppleSystem(_ client: Client) -> Bool {
        snapshot.entries[client]?.values.contains(where: \.isAppleSystem) ?? false
    }

    private func makeRows(_ entries: [Client: [Pane: Entry]]) -> [Row] {
        entries.map { client, entries in
            Row(client: client, name: AppInfo.name(client), icon: AppInfo.icon(client),
                entries: entries, deadline: deadline(for: client, entries: entries),
                isBlockedFromLocalNetwork: isBlockedFromLocalNetwork(client),
                isInternetLimited: isInternetLimited(client),
                canBlockLocalNetwork: filter.isOn,
                isRunning: client.filterKey.map { runningAppIDs.contains($0) || stoppableIDs.contains($0) } ?? false,
                localNetworkUntil: client.filterKey.flatMap { allowances.localNetwork[$0] },
                internetUntil: client.filterKey.flatMap { allowances.internet[$0] })
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Installed watched apps that can control the Mac or see what's on it right now.
    var exposedNames: [String] {
        rows(watched: true)
            .filter { row in Pane.control.contains(where: row.isAllowed) }
            .map(\.name)
    }

    /// Whether the menu bar lock is open: a watched app is running, or, unless the lock
    /// is set to follow running apps only, one can control the Mac or see what's on it.
    var lockIsOpen: Bool {
        !runningNames.isEmpty || !settings.lockFollowsRunningOnly && !exposedNames.isEmpty
    }

    /// Watched apps and known CLIs that are running now, helpers counted as their app.
    /// A CLI counts however it was started, including the two that share a row with an
    /// app: Claude Code run as `claude`, and T3 Code run as `t3` or as its background
    /// service. Other leftovers of a closed app, such as its updater, don't.
    var runningNames: [String] {
        runningAppIDs.union(runningCLIIDs)
            .filter { settings.isWatched(Client(key: $0)) }
            .map { AppInfo.name(Client(key: $0)) }
    }

    /// The outermost app a helper sits inside, such as Claude.app for Claude Helper.
    private nonisolated static func containingAppID(_ app: NSRunningApplication) -> String? {
        guard let path = app.bundleURL?.path, let end = path.range(of: ".app/") else { return nil }
        return Bundle(path: String(path[..<end.lowerBound]) + ".app")?.bundleIdentifier
    }

    /// Whether the app or CLI is running now, for the dot under its icon in the panel.
    func isRunning(_ client: Client) -> Bool {
        client.filterKey.map { runningIDs.contains($0) || stoppableIDs.contains($0) || runningCLIIDs.contains($0) } ?? false
    }

    /// Watched apps with the local network or the whole internet on only for now.
    var onForNowNames: [String] {
        rows(watched: true)
            .filter { row in
                [Pane.localNetwork, .internet].contains { pane in
                    row.isAllowed(pane) && row.allowedUntil(pane).map { $0 > clock } == true
                }
            }
            .map(\.name)
    }

    var statusText: String {
        Allowances.status(
            canReadTCC: snapshot.canReadTCC, exposed: exposedNames, running: runningNames, onForNow: onForNowNames)
    }

    /// Every installed app the settings could list, watched ones first.
    var knownClients: [Client] {
        let running = runningAppIDs.union(stoppableIDs).map(Client.init(key:)).filter(settings.isWatched)
        // A newly opened app can have no privacy entries, especially without
        // Full Disk Access. Offer it in Settings before the first grant. Merely
        // listing it here doesn't add it to the watched set or the panel. Finder and
        // the rest of Apple's apps wait until they're in a list: watching one by
        // mistake would have Stop All Apps stop it.
        let openApps = NSWorkspace.shared.runningApplications.compactMap { app -> Client? in
            guard app.activationPolicy == .regular, let id = app.bundleIdentifier else { return nil }
            let client = Client.bundle(id)
            return client.isApple ? nil : client
        }
        let known = Set(snapshot.entries.keys).union(settings.addedClients).union(networkClients)
            .union(running).union(openApps)
        return known.filter { !isMissing($0) && !isHidden($0) }.sorted {
            let (a, b) = (settings.isWatched($0), settings.isWatched($1))
            if a != b { return a }
            return AppInfo.name($0).localizedStandardCompare(AppInfo.name($1)) == .orderedAscending
        }
    }

    /// Whether the network filter is keeping an app or CLI off the local network now.
    func isBlockedFromLocalNetwork(_ client: Client) -> Bool {
        filter.isOn && client.filterKey.map(settings.localNetworkBlocked.contains) == true
    }

    // MARK: - Changing access

    /// A switch in the panel. Only System Settings can grant access, and only it
    /// can change command-line tools, so those open it. Local Network is Revoke's
    /// own block once the network filter is on, and System Settings' switch before.
    func set(_ pane: Pane, on: Bool, for client: Client) {
        if on, filter.isOn, let id = client.filterKey, let minutes = settings.profile(for: id).networkMinutes(pane) {
            if pane == .localNetwork, snapshot.entries[client]?[pane]?.access == .denied {
                if let url = pane.settingsURL { NSWorkspace.shared.open(url) }
            } else {
                setTimer(pane, for: client, duration: .timed(minutes))
            }
        } else if pane == .running {
            if on { open(client) } else { stop(client) }
        } else if pane == .internet {
            setInternetLimited(!on, for: client)
        } else if pane == .links {
            if on { giveLinksBack([client]) } else { revoke([client], panes: [.links], reason: nil) }
        } else if pane == .localNetwork, filter.isOn, let id = client.filterKey {
            setLocalNetworkBlocked(!on, for: [id])
            // macOS's own switch has to be on too.
            if on, snapshot.entries[client]?[.localNetwork]?.access == .denied, let url = pane.settingsURL {
                NSWorkspace.shared.open(url)
            }
        } else if !on, !pane.tccutilServices.isEmpty, client.bundleID != nil {
            revoke([client], panes: [pane], reason: nil)
        } else if on {
            openSettings(toGrant: pane, for: client)
        } else if let url = pane.settingsURL {
            NSWorkspace.shared.open(url)
        }
    }

    /// Opens System Settings at a pane for the person to give an app access, with the
    /// steps alongside for adding the app back to the list.
    func openSettings(toGrant pane: Pane, for client: Client) {
        guard let url = pane.settingsURL else { return }
        NSWorkspace.shared.open(url)
        onGrantNeeded?(client, pane)
    }

    /// Whether an app has this access now, as far as Revoke can read.
    func isAllowed(_ pane: Pane, for client: Client) -> Bool {
        snapshot.entries[client]?[pane]?.access == .allowed
    }

    /// A column switch in the Watched header row.
    func set(_ pane: Pane, on: Bool, forWatched rows: [Row]) {
        if pane == .running {
            if !on { stopAll() }
        } else if pane == .internet {
            // On gives the whole internet back to those that are limited; off limits
            // every watched app, each to its own developer's hosts.
            for row in rows where row.client.filterKey != nil && row.isInternetLimited == on {
                set(pane, on: on, for: row.client)
            }
        } else if pane == .links {
            if on {
                let blocked = rows.map(\.client).filter {
                    $0.bundleID.map(settings.linksBlocked.contains) == true
                        || snapshot.links[$0]?.guarded.isEmpty == false
                }
                giveLinksBack(blocked.isEmpty ? rows.map(\.client) : blocked)
            } else {
                revokeWatched(panes: [.links], reason: nil)
            }
        } else if pane == .localNetwork, filter.isOn {
            let clients = rows.map(\.client)
            let ids = clients.compactMap(\.filterKey)
            if on {
                let lift = Allowances.liftingLocalNetwork(
                    ids.filter(settings.localNetworkBlocked.contains),
                    minutes: { settings.profile(for: $0).localNetworkMinutes },
                    access: { snapshot.entries[Client(key: $0)]?[.localNetwork]?.access })
                for (id, minutes) in lift.timed { setTimer(pane, for: Client(key: id), duration: .timed(minutes)) }
                if !lift.ongoing.isEmpty { setLocalNetworkBlocked(false, for: lift.ongoing) }
                // Queued, so it isn't replaced by what the switches above report.
                if !lift.needSettings.isEmpty {
                    let names = lift.needSettings.map { AppInfo.name(Client(key: $0)) }.sorted().formatted(.list(type: .and))
                    enqueue { self.note("Allow Local Network for \(names) in System Settings, then start the timer in Revoke") }
                }
                let noneAllowed = clients.contains { snapshot.entries[$0]?[.localNetwork]?.access == .denied }
                    && !clients.contains { snapshot.entries[$0]?[.localNetwork]?.access == .allowed }
                if noneAllowed || !lift.needSettings.isEmpty, let url = pane.settingsURL {
                    NSWorkspace.shared.open(url)
                }
            } else {
                revokeWatched(panes: [.localNetwork], reason: nil)
            }
        } else if !on, !pane.tccutilServices.isEmpty {
            revokeWatched(panes: [pane], reason: nil)
        } else if let url = pane.settingsURL {
            NSWorkspace.shared.open(url)
        }
    }

    /// Only automatic runs consult the app's quit and sleep preferences.
    func revokeWatched(panes: [Pane] = Pane.access, trigger: RevocationTrigger = .manual, reason: String?) {
        let clients = Set(snapshot.entries.keys).union(settings.addedClients).union(networkClients)
            .union(runningAppIDs.union(stoppableIDs).map(Client.init(key:)))
        revoke(clients.filter { settings.shouldRevoke($0, on: trigger) }, panes: panes, reason: reason)
    }

    /// Clears the entries deleted apps left behind, all of them or the ones given.
    func removeLeftovers(_ clients: [Client]? = nil) {
        revoke(clients ?? leftoverRows.map(\.client), panes: Pane.allCases.filter { $0.tccService != nil } + [.other], reason: nil)
    }

    /// Reads the filter's lists now, for something that has to act on them as they
    /// are. The panel's copy goes stale when an allowance runs out: the filter takes
    /// access back by itself, and Revoke may have been started since it was given.
    func refreshFilterLists() async {
        guard filter.isOn else { return }
        if case .success(let limited) = await filter.limited() { settings.adoptInternetLimited(limited) }
        if case .success(let blocked) = await filter.blocked() { settings.adoptLocalNetworkBlocked(blocked) }
        await readAllowances()
    }

    /// Reads when each allowance ends, and keeps the minutes moving until the last one
    /// has. When one ends, the filter's lists have changed too, so those are read again.
    @discardableResult
    private func readAllowances() async -> Allowances? {
        let answer = await filter.allowances()
        let now = Date()
        // With the filter off nothing is on for now. With it on and no answer, the last
        // answer stands, so the timer below asks again rather than stopping for good.
        let read = filter.isOn ? allowances.replaced(by: answer, at: now) : Allowances()
        if read != allowances { allowances = read }
        clock = now
        allowanceTimer?.invalidate()
        allowanceTimer = nil
        // A missed first reply would otherwise leave no timer to refresh the
        // panel after a grant.
        let retry = answer == nil && filter.isOn
        missedAnswers = retry ? missedAnswers + 1 : 0
        let end = read.nextEnd
        // Each half minute, or just after the first one ends, whichever comes first.
        var wakes = end.map { [$0.addingTimeInterval(1), now.addingTimeInterval(30)] } ?? []
        if retry { wakes.append(now.addingTimeInterval(Allowances.retryDelay(misses: missedAnswers))) }
        guard let wake = wakes.min() else { return answer }
        let timer = Timer(fire: wake, interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if retry {
                    // Ask outside the queue, which would disable the panel's switches and
                    // report the same error each time. Once the filter answers, read its
                    // lists again.
                    Task { if await self.readAllowances() != nil { self.readFilterBlocklist() } }
                } else if let end, Date() >= end {
                    self.readFilterBlocklist()
                } else {
                    Task { await self.readAllowances() }
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        allowanceTimer = timer
        return answer
    }

    /// A choice in the panel applies to one switch. The filter changes its
    /// deadline or lifts its restriction without an intervening block.
    func setTimer(_ pane: Pane, for client: Client, duration: NetworkDuration, replacing end: Date? = nil) {
        guard let id = client.filterKey, filter.isOn else { return }
        if end == nil {
            guard case .timed = duration,
                  Allowances.availableTimers(for: client, filterIsOn: filter.isOn,
                      localBlocked: isBlockedFromLocalNetwork(client), localAccess: snapshot.entries[client]?[.localNetwork]?.access,
                      internetLimited: isInternetLimited(client)).contains(pane) else { return }
        }
        allowNetwork(pane, for: [id], duration: duration, replacing: end)
    }

    /// Shows the network filter's own list of blocked apps in the panel.
    private func readFilterBlocklist() {
        enqueue {
            if case .success(let limited) = await self.filter.limited() {
                self.settings.adoptInternetLimited(limited)
            }
            await self.readAllowances()
            switch await self.filter.blocked() {
            case .success(let list):
                self.settings.adoptLocalNetworkBlocked(list)
                await self.readAllowances()
            case .failure(let error):
                let text = "Couldn't read which apps the network filter blocks: \(error.localizedDescription)"
                log.error("\(text, privacy: .public)")
                self.lastActivity = Activity(text: text, isError: true)
            }
        }
    }

    /// A Local Network switch in the panel, sent to the network filter.
    private func setLocalNetworkBlocked(_ block: Bool, for ids: [String]) {
        let names = ids.map { AppInfo.name(Client(key: $0)) }.sorted().formatted(.list(type: .and))
        enqueue {
            let result = if block { await self.filter.block(ids) } else { await self.filter.unblock(ids) }
            let text: String
            var isError = false
            switch result {
            case .success(let list):
                self.settings.adoptLocalNetworkBlocked(list)
                await self.readAllowances()
                text = block ? "Blocked Local Network for \(names)" : "Stopped blocking Local Network for \(names)"
            case .failure(let error):
                text = "Couldn't \(block ? "block" : "stop blocking") Local Network for \(names): \(error.localizedDescription)"
                isError = true
            }
            log.notice("\(text, privacy: .public)")
            self.lastActivity = Activity(text: text, isError: isError)
        }
    }

    // MARK: - The internet

    /// Whether the filter is keeping an app or CLI to its model provider's hosts now.
    func isInternetLimited(_ client: Client) -> Bool {
        filter.isOn && client.filterKey.map(settings.internetLimited.contains) == true
    }

    /// The hosts an app or CLI keeps when it's limited: its developer's own and the ones
    /// added in Settings.
    func internetHosts(for client: Client) -> [String] {
        let own = (client.internetVendor ?? client.vendor).flatMap { InternetHosts.builtIn[$0] } ?? []
        return Array(Set(own + settings.extraInternetHosts)).sorted()
    }

    /// The panel's choice between the whole internet and the app's model provider
    /// only. Network requests can also lift a limit with the person's consent.
    func setInternetLimited(_ limit: Bool, for client: Client) {
        guard let id = client.filterKey else { return }
        let name = AppInfo.name(client)
        let hosts = internetHosts(for: client)
        enqueue {
            let result = if limit { await self.filter.limitInternet([id], hosts: hosts) } else { await self.filter.unlimitInternet([id]) }
            let text: String
            var isError = false
            switch result {
            case .success(let list):
                self.settings.adoptInternetLimited(list)
                await self.readAllowances()
                if !limit {
                    text = "\(name) can reach the whole internet again"
                } else if hosts.isEmpty {
                    text = "Kept \(name) off the internet. Add its model's hosts in Settings to let those through"
                } else {
                    text = "Kept \(name) to \(hosts.formatted(.list(type: .and))) on the internet"
                }
            case .failure(let error):
                text = "Couldn't \(limit ? "limit" : "stop limiting") the internet for \(name): \(error.localizedDescription)"
                isError = true
            }
            log.notice("\(text, privacy: .public)")
            self.lastActivity = Activity(text: text, isError: isError)
        }
    }

    enum NetworkDuration {
        case timed(Int)
        case ongoing
    }

    /// The same filter operations serve the request dialog and the panel.
    /// A waiting command should only hear yes once the filter has replied.
    func allowNetwork(_ pane: Pane, for ids: [String], duration: NetworkDuration, replacing end: Date? = nil,
                      completion: @escaping (Bool) -> Void = { _ in }) {
        guard !ids.isEmpty, pane == .localNetwork || pane == .internet else { return completion(false) }
        let names = ids.map { AppInfo.name(Client(key: $0)) }.sorted().formatted(.list(type: .and))
        let access = pane == .internet ? "the whole internet" : pane.title
        enqueue {
            if let end {
                let current = await self.filter.allowances()
                let now = Date()
                guard let current, ids.allSatisfy({ current.matches(pane, id: $0, end: end, now: now) }) else {
                    await self.refreshFilterLists()
                    self.lastActivity = Activity(text: "Couldn't confirm the timer for \(names). Check the switch again.", isError: true)
                    return completion(false)
                }
            }
            let result: Result<[String], NetworkFilter.Failure>
            let detail: String
            switch duration {
            case .timed(let minutes):
                detail = "for \(Settings.describe(minutes: minutes))"
                result = pane == .internet
                    ? await self.filter.allowInternet(ids, minutes: minutes)
                    : await self.filter.allow(ids, minutes: minutes)
            case .ongoing:
                detail = "without a timer"
                result = pane == .internet
                    ? await self.filter.unlimitInternet(ids)
                    : await self.filter.unblock(ids)
            }
            let text: String
            let succeeded: Bool
            switch result {
            case .success(let list):
                if pane == .internet { self.settings.adoptInternetLimited(list) }
                else { self.settings.adoptLocalNetworkBlocked(list) }
                let current = await self.readAllowances()
                // The filter ignores timer requests for unrestricted apps.
                // An empty effective blocklist alone doesn't confirm a timer.
                switch duration {
                case .timed:
                    succeeded = Set(ids).isDisjoint(with: list)
                        && ids.allSatisfy { current?.deadline(pane, id: $0) != nil }
                case .ongoing:
                    succeeded = Set(ids).isDisjoint(with: list)
                }
                text = succeeded ? "Allowed \(access) for \(names) \(detail)"
                    : "Couldn’t confirm \(access) for \(names). Check the switch again."
            case .failure(let error):
                text = "Couldn't allow \(access) for \(names): \(error.localizedDescription)"
                succeeded = false
            }
            log.notice("\(text, privacy: .public)")
            self.lastActivity = Activity(text: text, isError: !succeeded)
            completion(succeeded)
        }
    }

    /// `reason` finishes "Revoked access for … when …"; nil means the person asked.
    func revoke(_ clients: [Client], panes: [Pane], reason: String?) {
        let ids = clients.compactMap(\.filterKey).sorted()
        guard !ids.isEmpty else { return }
        // Notice level keeps a record: log show --predicate 'subsystem == "dev.benjweaver.Revoke"'
        log.notice("Revoking \(panes.map(\.shortTitle), privacy: .public) for \(ids, privacy: .public)")
        enqueue { await self.perform(ids: ids, panes: panes, reason: reason) }
    }

    /// Runs after everything already asked for, one thing at a time.
    private func enqueue(_ work: @escaping @MainActor () async -> Void) {
        pending += 1
        isRevoking = true
        let previous = queue
        queue = Task {
            await previous?.value
            await work()
            pending -= 1
            isRevoking = pending > 0
            if pending == 0 { enforceTimeLimit() }
        }
    }

    private func perform(ids: [String], panes: [Pane], reason: String?) async {
        refresh()
        let before = snapshot
        // Local Network is the network filter's block, for installed apps. Every one
        // is sent, blocked already or not, since the panel's copy of the list may be stale.
        var newlyBlocked: Set<String> = []
        var filterFailure: String?
        let installed = ids.filter { !isMissing(Client(key: $0)) }
        if panes.contains(.localNetwork), filter.isOn, !installed.isEmpty {
            let wasBlocked = settings.localNetworkBlocked
            switch await filter.block(installed) {
            case .success(let list):
                settings.adoptLocalNetworkBlocked(list)
                newlyBlocked = Set(installed).intersection(list).subtracting(wasBlocked)
                // Blocking ends a block lifted for a while, so "On for now" lets go of it too.
                await readAllowances()
            case .failure(let error):
                filterFailure = error.localizedDescription
            }
        }
        // The whole internet, given for a while to an app that's kept to its model,
        // ends with the rest: "for now" doesn't outlast a revocation. Only when more
        // than one kind of access is being taken, so the Local Network switch by
        // itself leaves it. An app that isn't limited is left alone, as Internet is a
        // choice per app that no revocation makes, unless the person chose in Settings
        // or the app’s profile to have revoking limit the internet too.
        if panes.count > 1, panes.contains(.localNetwork), filter.isOn {
            for id in installed where settings.limitsInternetOnRevoke(id) || allowances.internet[id] != nil {
                switch await filter.limitInternet([id], hosts: internetHosts(for: Client(key: id))) {
                case .success(let list): settings.adoptInternetLimited(list)
                case .failure(let error): filterFailure = filterFailure ?? error.localizedDescription
                }
            }
            await readAllowances()
        }
        var failures: [String: String] = [:]
        // Links. Automatic runs leave file types be: macOS asks the person to confirm
        // each one, and nobody may be there to answer.
        if panes.contains(.links) {
            for id in ids {
                let client = Client(key: id)
                guard client.bundleID != nil, !isMissing(client) else { continue }
                if let error = await takeLinks(of: client, files: reason == nil) {
                    failures[AppInfo.name(client)] = error
                }
            }
        }
        let services = panes.flatMap(\.tccutilServices)
        for id in ids where !services.isEmpty {
            let client = Client(key: id)
            guard client.bundleID != nil else { continue }
            if let error = await Revoker.reset(services, for: id, installed: AppInfo.hasAppBundle(client)) {
                log.error("tccutil reset \(services, privacy: .public) \(id, privacy: .public): \(error, privacy: .public)")
                failures[AppInfo.name(client)] = error
            }
        }
        refresh()

        // Report what changed: installed apps that lost access, and deleted apps
        // whose entries are gone.
        var revoked: [String] = []
        var cleared = 0
        for client in ids.map(Client.init(key:)) {
            if isMissing(client) {
                if panes.contains(where: { before.entries[client]?[$0] != nil && snapshot.entries[client]?[$0] == nil }) {
                    cleared += 1
                }
            } else if panes.contains(where: {
                before.entries[client]?[$0]?.access == .allowed && snapshot.entries[client]?[$0]?.access != .allowed
            }) || client.filterKey.map(newlyBlocked.contains) == true
                && before.entries[client]?[.localNetwork]?.access != .denied {
                revoked.append(AppInfo.name(client))
            }
        }
        let what = panes.count == 1 ? panes[0].shortTitle : "access"
        var changes: [String] = []
        if !revoked.isEmpty {
            changes.append(panes == [.links] ? "switched Links off for \(revoked.formatted(.list(type: .and)))"
                : "revoked \(what) for \(revoked.formatted(.list(type: .and)))")
        }
        // What Revoke can't see, it can only say it reset.
        if panes.contains(.other) {
            let reset = ids.map(Client.init(key:)).filter { $0.bundleID != nil && !isMissing($0) }.map(AppInfo.name)
                .filter { failures[$0] == nil }.sorted()
            if !reset.isEmpty { changes.append("reset other access for \(reset.formatted(.list(type: .and)))") }
        }
        if cleared > 0 { changes.append("cleared what \(cleared) deleted \(cleared == 1 ? "app" : "apps") left behind") }

        var text: String
        if let failure = failures.min(by: { $0.key < $1.key }) {
            text = "Couldn't revoke \(what) for \(failure.key): \(failure.value)"
        } else if let filterFailure {
            text = "Couldn't block Local Network: \(filterFailure)"
        } else if !before.canReadTCC {
            text = "Revoked \(what) for watched apps"
        } else if changes.isEmpty {
            // Automatic runs often find nothing to do; only answer a click.
            guard reason == nil else { return }
            text = "Nothing to revoke"
        } else {
            let sentence = changes.joined(separator: " and ")
            text = sentence.prefix(1).uppercased() + sentence.dropFirst()
        }
        if let reason { text += " when \(reason)" }
        log.notice("\(text, privacy: .public)")
        lastActivity = Activity(text: text, isError: !failures.isEmpty || filterFailure != nil)
    }

    /// Resets access Revoke can't see, like Automation or the microphone, so the app
    /// asks again the next time it needs it.
    func reset(_ access: [OtherAccess], for client: Client) {
        reset(access, for: [client])
    }

    func reset(_ access: [OtherAccess], for clients: [Client]) {
        let ids = clients.compactMap(\.bundleID).sorted()
        guard !ids.isEmpty, !access.isEmpty else { return }
        let services = access.flatMap(\.tccutilServices)
        let what = access.count == 1 ? access[0].title : "other access"
        log.notice("Resetting \(services, privacy: .public) for \(ids, privacy: .public)")
        enqueue {
            var failures: [String: String] = [:]
            for id in ids {
                let client = Client.bundle(id)
                if let error = await Revoker.reset(services, for: id, installed: !self.isMissing(client)) {
                    failures[AppInfo.name(client)] = error
                }
            }
            let text: String
            if let failure = failures.min(by: { $0.key < $1.key }) {
                text = "Couldn't reset \(what) for \(failure.key): \(failure.value)"
            } else if ids.count == 1 {
                text = "Reset \(what) for \(AppInfo.name(.bundle(ids[0]))): it asks again next time"
            } else {
                text = "Reset \(what) for watched apps: they ask again next time"
            }
            log.notice("\(text, privacy: .public)")
            self.lastActivity = Activity(text: text, isError: !failures.isEmpty)
        }
    }

    /// Something worth a line in the panel that happened outside the model.
    func note(_ text: String) {
        lastActivity = Activity(text: text, isError: false)
    }

    // MARK: - Links

    /// Makes Revoke the handler for every link the app opens itself, saving which app
    /// had each to give back. Returns why something failed, if it did.
    private func takeLinks(of client: Client, files: Bool) async -> String? {
        guard let id = client.bundleID, let links = snapshot.links[client] else { return nil }
        settings.setLinksBlocked(id, true)
        var error: String?
        for link in links.open where files || !link.isFile {
            do {
                if let owner = try await Links.take(link, for: Bundle.main.bundleURL,
                                                    save: { settings.setLinkOwner($0, for: link) }) {
                    log.notice("Took \(link.description, privacy: .public) from \(owner.bundleID, privacy: .public)")
                }
            } catch let failure {
                log.error("Couldn't take \(link.description, privacy: .public): \(failure.localizedDescription, privacy: .public)")
                error = error ?? failure.localizedDescription
            }
        }
        refresh()
        return error
    }

    /// Gives apps back the links Revoke stands in for, and stops asking about them.
    func giveLinksBack(_ clients: [Client]) {
        enqueue { await self.performGiveLinksBack(clients) }
    }

    /// Every app's links, as when Revoke is about to be removed.
    func giveAllLinksBack() {
        let clients = Set(settings.linksBlocked.map(Client.bundle))
            .union(settings.linkOwners.values.map { .bundle(AppInfo.linkClient($0.bundleID)) })
        enqueue { await self.performGiveLinksBack(Array(clients), all: true) }
    }

    private func performGiveLinksBack(_ clients: [Client], all: Bool = false) async {
        let ids = Set(clients.compactMap(\.bundleID))
        for id in ids { settings.setLinksBlocked(id, false) }
        let mine = settings.linkOwners.filter { ids.contains(AppInfo.linkClient($0.value.bundleID)) }
        let (restored, failure) = await Self.restore(mine, settings: settings)
        refresh()
        let names = ids.map { AppInfo.name(.bundle($0)) }.sorted()
        let text: String
        if let failure {
            text = "Couldn't give every link back: \(failure)"
        } else if all {
            text = restored == 0 ? "No app's links needed giving back" : "Gave every app its links back"
        } else {
            text = "\(names.formatted(.list(type: .and))) \(names.count == 1 ? "opens" : "open") from links and files again"
        }
        log.notice("\(text, privacy: .public)")
        lastActivity = Activity(text: text, isError: failure != nil)
    }

    /// Finds the app for each link Revoke stands in for without knowing whose it was.
    /// Revoke 1.8.0 and earlier could take a link and not save its app, when macOS
    /// confirmed the change late. Revoke then couldn't open it or give it back.
    static func adoptLinks(settings: Settings) {
        guard let me = Bundle.main.bundleIdentifier else { return }
        let ids = Set(AppInfo.knownLinkApps).union(settings.linksBlocked)
        var links: Set<Link> = []
        for id in ids {
            guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { continue }
            links.formUnion(AppInfo.declaredLinks(app))
        }
        for link in links.sorted() where settings.linkOwners[link] == nil {
            guard let handler = Links.handler(for: link), Links.bundleID(ofAppAt: handler) == me,
                  let owner = Links.likelyOwner(of: link, besides: me, among: ids) else { continue }
            settings.setLinkOwner(owner, for: link)
            log.notice("Found \(link.description, privacy: .public) without its app: it's \(owner.bundleID, privacy: .public)'s")
        }
    }

    /// Gives each link back to its app, where Revoke still has it. Returns how many
    /// went back, and why one didn't.
    static func restore(_ owners: [Link: LinkOwner], settings: Settings) async -> (Int, String?) {
        let me = Bundle.main.bundleIdentifier
        var restored = 0
        var failure: String?
        for (link, owner) in owners.sorted(by: { $0.key < $1.key }) {
            // Something else took it since; it isn't Revoke's to give.
            guard let handler = Links.handler(for: link), Links.bundleID(ofAppAt: handler) == me else {
                settings.setLinkOwner(nil, for: link)
                continue
            }
            do {
                try await Links.restore(link, to: owner)
                settings.setLinkOwner(nil, for: link)
                restored += 1
                log.notice("Gave \(link.description, privacy: .public) back to \(owner.bundleID, privacy: .public)")
            } catch {
                log.error("Couldn't give \(link.description, privacy: .public) back: \(error.localizedDescription, privacy: .public)")
                failure = failure ?? error.localizedDescription
            }
        }
        return (restored, failure)
    }

    /// Takes link schemes back from apps that made themselves their handler again, as
    /// ChatGPT does each time it starts. File types are left, since macOS would ask
    /// the person out of nowhere; the switch shows they're open again.
    private func keepLinksBlocked() {
        // Only links can have changed hands in between, so look at those first. The
        // first look after launch goes on regardless, for links taken while Revoke was quit.
        guard !checkedLinks || readLinks(known: snapshot.entries.keys) != snapshot.links else { return }
        checkedLinks = true
        refresh()
        let retaken = snapshot.links.filter { client, links in
            client.bundleID.map(settings.linksBlocked.contains) == true && links.open.contains { !$0.isFile }
        }
        guard !retaken.isEmpty else { return }
        enqueue {
            var names: [String] = []
            for client in retaken.keys.sorted(by: { $0.key < $1.key }) {
                let before = self.snapshot.links[client]?.open.filter { !$0.isFile } ?? []
                _ = await self.takeLinks(of: client, files: false)
                if self.snapshot.links[client]?.open.filter({ !$0.isFile }) != before { names.append(AppInfo.name(client)) }
            }
            guard !names.isEmpty else { return }
            let text = "\(names.formatted(.list(type: .and))) registered \(names.count == 1 ? "its" : "their") links again, so Revoke took them back"
            log.notice("\(text, privacy: .public)")
            self.lastActivity = Activity(text: text, isError: false)
        }
    }

    // MARK: - Stopping apps

    /// Opens the app, as switching Running on does.
    private func open(_ client: Client) {
        if client.isCLI || !AppInfo.hasAppBundle(client) {
            lastActivity = Activity(text: "Start \(AppInfo.name(client)) from your terminal or T3 Code", isError: false)
            return
        }
        guard let id = client.bundleID, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else {
            lastActivity = Activity(text: "Revoke can't find \(AppInfo.name(client)) to open it", isError: true)
            return
        }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { [weak self] _, error in
            DispatchQueue.main.async {
                let text = error.map { "Couldn't open \(AppInfo.name(client)): \($0.localizedDescription)" } ?? "Opened \(AppInfo.name(client))"
                self?.lastActivity = Activity(text: text, isError: error != nil)
                self?.refreshRunning()
            }
        }
    }

    /// Stops the app or CLI, its helpers, and everything they started.
    func stop(_ client: Client) {
        guard let id = client.filterKey else { return }
        enqueue { await self.performStop([id], none: "\(AppInfo.name(client)) isn't running") }
    }

    /// Stops every watched app and CLI that way, and leaves their switches as they are.
    func stopAll() {
        let ids = watchedFilterKeys
        enqueue { await self.performStop(ids, none: "No watched apps are running") }
    }

    private func performStop(_ ids: [String], none: String) async {
        let found = Processes.pids(of: ids)
        guard !found.isEmpty else {
            lastActivity = Activity(text: none, isError: false)
            return
        }
        let count = await Processes.stop(found.values.reduce(into: Set()) { $0.formUnion($1) })
        let names = found.keys.map { AppInfo.name(Client(key: $0)) }.sorted()
        let text = "Stopped \(names.formatted(.list(type: .and))) (\(count) \(count == 1 ? "process" : "processes"))"
        log.notice("\(text, privacy: .public)")
        lastActivity = Activity(text: text, isError: false)
        refreshRunning()
    }

    // MARK: - Automatic revoking

    /// Quitting a watched app revokes opted-in apps from its developer once
    /// none of that developer's watched apps still have windows open. Quitting
    /// ChatGPT also covers Codex Computer Use, which runs in the background.
    func appDidQuit(_ app: NSRunningApplication) {
        guard app.activationPolicy == .regular,
              let id = app.bundleIdentifier, settings.isWatched(.bundle(id)),
              let vendor = Client.bundle(id).vendor else { return }
        let othersOpen = NSWorkspace.shared.runningApplications.contains { other in
            guard other.processIdentifier != app.processIdentifier, other.activationPolicy == .regular,
                  let otherID = other.bundleIdentifier else { return false }
            let client = Client.bundle(otherID)
            return client.vendor == vendor && settings.isWatched(client)
        }
        guard !othersOpen else { return }
        revokeWatched(trigger: .quit(vendor: vendor), reason: "\(AppInfo.name(.bundle(id))) quit")
    }

    func sleepOrLock(reason: String) {
        revokeWatched(trigger: .sleepOrLock, reason: reason)
    }

    private func deadline(for client: Client, entries: [Pane: Entry]) -> Date? {
        guard let limit = settings.timeLimit(for: client) else { return nil }
        return limit.nextDeadline(entries: entries, seenRunning: seenRunning[client.key])
    }

    /// Notes when Revoke first saw each app running, for the time limit.
    private func noteRunning(_ ids: Set<String>) {
        let now = Date()
        let new = ids.filter { seenRunning[$0] == nil }
        guard !new.isEmpty else { return }
        for id in new { seenRunning[id] = now }
        enforceTimeLimit()
    }

    /// Revokes whatever is past its time limit and sets a timer for the next one.
    /// While a revocation is running this waits; it runs again when the queue empties.
    ///
    /// Access in the privacy lists counts from when it was granted. Other access and
    /// Local Network, which Revoke can't see or date, count from when Revoke saw the
    /// app running: an app that is running or ran since gets them reset and blocked
    /// once each time limit.
    private func enforceTimeLimit() {
        deadlineTimer?.invalidate()
        deadlineTimer = nil
        guard settings.hasTimeLimits, pending == 0 else { return }

        let now = Date()
        var next: Date?
        func wake(at date: Date) { next = min(next ?? date, date) }
        let clients = Set(snapshot.entries.keys).union(seenRunning.keys.map(Client.init(key:)))
        for client in clients {
            guard let id = client.filterKey, let limit = settings.timeLimit(for: client) else { continue }
            if let retry = limitRetry[id] {
                if retry > now { wake(at: retry); continue }
                limitRetry[id] = nil
            }
            var due: [Pane] = []
            if client.bundleID != nil {
                for pane in Pane.allCases where pane.tccService != nil {
                    guard let deadline = limit.deadline(for: snapshot.entries[client]?[pane]) else { continue }
                    if deadline <= now { due.append(pane) } else { wake(at: deadline) }
                }
            }
            var ranTooLong = false
            if let seen = seenRunning[id] {
                let deadline = limit.deadline(since: seen)
                if deadline <= now { ranTooLong = true } else { wake(at: deadline) }
            }
            guard !due.isEmpty || ranTooLong else { continue }

            var panes: [Pane] = client.bundleID != nil ? due + [.links, .other] : []
            if ranTooLong {
                panes.append(.localNetwork)
                // The next limit counts from now while it's still running, or from
                // when it next runs.
                let running = runningAppIDs.contains(id) || !Processes.pids(of: [id]).isEmpty
                seenRunning[id] = running ? now : nil
            }
            guard !panes.isEmpty else { continue }
            revokeForTimeLimit(client, panes: panes, due: due)
        }

        if let next {
            let timer = Timer(fire: next, interval: 0, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            }
            RunLoop.main.add(timer, forMode: .common)
            deadlineTimer = timer
        }
    }

    /// Revokes one app's access at its time limit. If what was due is still allowed
    /// afterward, because tccutil failed or macOS kept the entry, the app waits a few
    /// minutes before the next try rather than running tccutil again at once.
    private func revokeForTimeLimit(_ client: Client, panes: [Pane], due: [Pane]) {
        guard let id = client.filterKey else { return }
        log.notice("Revoking \(panes.map(\.shortTitle), privacy: .public) for \(id, privacy: .public) at its time limit")
        enqueue {
            await self.perform(ids: [id], panes: panes, reason: "its time limit ran out")
            let now = Date()
            guard let limit = self.settings.timeLimit(for: client) else { return }
            let stillDue = due.contains { pane in
                limit.deadline(for: self.snapshot.entries[client]?[pane]).map { $0 <= now } ?? false
            }
            if stillDue { self.limitRetry[id] = now.addingTimeInterval(Self.limitRetryDelay) }
        }
    }
}

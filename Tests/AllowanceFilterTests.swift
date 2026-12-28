import Foundation
import Testing

/// Exercise the actual filter state transitions without starting a listener or
/// touching the installed filter. Every test gets its own preferences domain.
struct AllowanceFilterTests {
    @Test func panelOnlyOffersTimersForRestrictionsItCanLift() {
        let app = Client.bundle("org.example.app")
        func choices(_ client: Client, filter: Bool = true, local: Bool = true,
                     system: Access? = nil, internet: Bool = true) -> [Pane] {
            Allowances.availableTimers(for: client, filterIsOn: filter, localBlocked: local,
                                       localAccess: system, internetLimited: internet)
        }
        #expect(choices(app) == [.localNetwork, .internet])
        #expect(choices(app, system: .allowed, internet: false) == [.localNetwork])
        #expect(choices(app, system: .denied) == [.internet])
        #expect(choices(app, local: false) == [.internet])
        #expect(choices(app, filter: false).isEmpty)
        #expect(choices(.path("/example/tool")).isEmpty)
        #expect(choices(.cli("cli:codex")) == [.localNetwork, .internet])
        #expect(choices(app, local: false, internet: false).isEmpty)
    }

    @Test func theWatchedSwitchNamesAppsThatNeedSystemSettingsFirst() {
        let minutes = ["org.example.a": 5, "org.example.b": 15]
        let access: [String: Access] = ["org.example.a": .denied, "org.example.b": .allowed, "org.example.c": .denied]
        let lift = Allowances.liftingLocalNetwork(["org.example.a", "org.example.b", "org.example.c", "org.example.d"],
                                                  minutes: { minutes[$0] }, access: { access[$0] })
        #expect(lift.timed.map(\.id) == ["org.example.b"])
        #expect(lift.timed.map(\.minutes) == [15])
        #expect(lift.ongoing == ["org.example.c", "org.example.d"])
        #expect(lift.needSettings == ["org.example.a"])
    }

    @Test func aSilentFilterIsAskedLessAndLessOften() {
        #expect([0, 1, 2, 3, 6, 7, 5000].map(Allowances.retryDelay) == [5, 5, 10, 20, 160, 300, 300])
    }

    @Test func applesOwnAppsAreToldApart() {
        #expect(Client.bundle("com.apple.finder").isApple)
        #expect(!Client.bundle("com.applesauce.app").isApple)
        #expect(!Client.path("/usr/bin/example").isApple)
    }

    @Test func networkListIncludesAppsWithOnlyATimerAndDeduplicatesThem() {
        let end = Date(timeIntervalSince1970: 500)
        let timers = Allowances(localNetwork: ["org.example.a": end, "org.example.b": end],
                                internet: ["org.example.a": end, "cli:codex": end])
        let clients = timers.clients(blocked: ["cli:codex"], limited: ["org.example.d"])
        #expect(clients == [.bundle("org.example.a"), .bundle("org.example.b"),
                            .cli("cli:codex"), .bundle("org.example.d")])
    }

    @Test func timeChangesCountFromNowAndRestoreTheOriginalRestrictions() throws {
        let suite = "org.example.revoke.tests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let id = "org.example.app"
        let hosts = ["example.org"]
        let start = Date(timeIntervalSince1970: 100_000)
        func restart(at minute: Int) -> ControlService {
            ControlService(defaults: defaults, currentDate: { start.addingTimeInterval(Double(minute * 60)) })
        }

        let service = restart(at: 0)
        service.block([id]) { _ in }
        service.limitInternet([id], hosts: hosts) { _ in }
        service.allow([id], minutes: 15) { _ in }
        service.allowInternet([id], minutes: 15) { _ in }

        // Ten minutes later, extend one and shorten the other.
        let changed = restart(at: 10)
        changed.allow([id], minutes: 30) { #expect($0.isEmpty) }
        changed.allowInternet([id], minutes: 1) { #expect($0.isEmpty) }
        #expect(changed.internetHosts(for: [id]) == nil)
        #expect(!changed.blocks(any: [id]))
        let earlier = restart(at: 11)
        #expect(earlier.internetHosts(for: [id]) == hosts)
        #expect(!earlier.blocks(any: [id]))
        #expect(!restart(at: 39).blocks(any: [id]))
        let expired = restart(at: 40)
        #expect(expired.blocks(any: [id]))
        expired.getAllowances { local, internet in
            #expect(local.isEmpty && internet.isEmpty)
        }
    }

    @Test func staleTimerCannotBeKeptOn() {
        let now = Date(timeIntervalSince1970: 1000)
        let end = now.addingTimeInterval(60)
        let id = "org.example.app"
        let current = Allowances(localNetwork: [id: end], internet: [id: end.addingTimeInterval(30)])
        #expect(current.matches(.localNetwork, id: id, end: end, now: now))
        #expect(!current.matches(.internet, id: id, end: end, now: now))
        #expect(!current.matches(.localNetwork, id: id, end: end, now: end))
        #expect(!current.matches(.localNetwork, id: "org.example.other", end: end, now: now))
        #expect(!Allowances().matches(.localNetwork, id: id, end: end, now: now))
        #expect(!current.matches(.deviceControl, id: id, end: end, now: now))
    }

    @Test func keepOnClearsOnlyOneTimerAndSurvivesRestart() throws {
        let suite = "org.example.revoke.tests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let service = ControlService(defaults: defaults)
        let a = "org.example.app"
        let b = "org.example.helper"
        service.block([a, b]) { _ in }
        service.limitInternet([a, b], hosts: ["example.org"]) { _ in }
        #expect(service.blocks(any: [a]))
        #expect(service.internetHosts(for: [b]) == ["example.org"])
        service.allow([a, b], minutes: 5) { _ in }
        service.allowInternet([a, b], minutes: 10) { _ in }
        #expect(!service.blocks(any: [a, b]))
        #expect(service.internetHosts(for: [a, b]) == nil)
        service.unblock([a]) { #expect($0.isEmpty) }
        service.unlimitInternet([b]) { #expect($0.isEmpty) }

        for filter in [service, ControlService(defaults: defaults)] {
            #expect(!filter.blocks(any: [a, b]))
            #expect(filter.internetHosts(for: [a, b]) == nil)
            filter.getAllowances { local, internet in
                #expect(Set(local.keys) == [b])
                #expect(Set(internet.keys) == [a])
            }
        }
        // Only the original timed restrictions remain. A later manual block
        // must work even before the old deadline.
        service.block([b]) { #expect($0 == [b]) }
        service.limitInternet([a], hosts: []) { #expect($0 == [a]) }
        #expect(!service.blocks(any: [a]))
        #expect(service.internetHosts(for: [b]) == nil)
        service.block([a]) { _ in }
        service.limitInternet([b], hosts: []) { _ in }
        #expect(service.blocks(any: [a]))
        #expect(service.internetHosts(for: [b]) == [])
        service.getAllowances { local, internet in
            #expect(local.isEmpty && internet.isEmpty)
        }
    }
}

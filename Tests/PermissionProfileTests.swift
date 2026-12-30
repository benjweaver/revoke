import Foundation
import Testing

@MainActor
struct PermissionProfileTests {
    private let app = Client.bundle("org.example.app")
    private let helper = Client.bundle("org.example.app.helper")
    private let start = Date(timeIntervalSince1970: 1_000_000)

    private func withSettings(_ test: (Settings, UserDefaults) throws -> Void) throws {
        let suite = "org.example.revoke.tests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = Settings(defaults: defaults)
        settings.setWatched(app, true)
        settings.setWatched(helper, true)
        try test(settings, defaults)
    }

    @Test func onlyExplicitOverridesSurviveGlobalChangesAndRestart() throws {
        try withSettings { settings, defaults in
            let choices = PermissionProfile(revokeOnQuit: false, revokeLimitsInternet: true, limitMinutes: 0,
                                            localNetworkMinutes: 15, internetMinutes: 60)
            settings.setProfile(choices, for: app.key)
            settings.revokeAfterLimit = true
            settings.revokeOnQuit = true
            settings.revokeOnSleepOrLock = true
            let restored = Settings(defaults: defaults)
            #expect(restored.profile(for: app.key) == choices)
            #expect(restored.profile(for: helper.key) == PermissionProfile())
            #expect(restored.profiledClients == [app])
            #expect(restored.timeLimit(for: app) == nil)
            #expect(restored.timeLimit(for: helper)?.minutes == 30)
            #expect(restored.limitsInternetOnRevoke(app.key))
            #expect(!restored.limitsInternetOnRevoke(helper.key))
            #expect(restored.shouldRevoke(app, on: .sleepOrLock))
            #expect(!restored.shouldRevoke(app, on: .quit(vendor: "org.example")))
            #expect(restored.shouldRevoke(helper, on: .quit(vendor: "org.example")))
        }
    }

    @Test func automaticTriggersRespectWatchingAndLeaveManualRevokeAvailable() throws {
        try withSettings { settings, _ in
            settings.setProfile(PermissionProfile(revokeOnQuit: true, revokeOnSleepOrLock: true,
                                                  revokeLimitsInternet: false, limitMinutes: 5), for: helper.key)
            settings.revokeLimitsInternet = true
            #expect(!settings.limitsInternetOnRevoke(helper.key))
            #expect(settings.limitsInternetOnRevoke(app.key))
            #expect(settings.shouldRevoke(helper, on: .quit(vendor: "org.example")))
            #expect(!settings.shouldRevoke(helper, on: .quit(vendor: "org.other")))
            #expect(settings.shouldRevoke(helper, on: .sleepOrLock))
            #expect(!settings.shouldRevoke(app, on: .sleepOrLock))
            #expect(settings.shouldRevoke(app, on: .manual))
            settings.setWatched(helper, false)
            #expect(!settings.shouldRevoke(helper, on: .manual))
            #expect(!settings.shouldRevoke(helper, on: .sleepOrLock))
            #expect(!settings.shouldRevoke(helper, on: .quit(vendor: "org.example")))
            #expect(settings.timeLimit(for: helper) == nil)
            #expect(settings.profile(for: helper.key).limitMinutes == 5)
        }
    }

    @Test func panelShowsTheFirstApplicableDeadline() {
        let limit = AccessLimit(minutes: 5, start: start)
        let later = start.addingTimeInterval(30)
        let entries: [Pane: Entry] = [
            .screenRecording: Entry(access: .allowed, since: later),
            .deviceControl: Entry(access: .denied, since: start),
            .localNetwork: Entry(access: .allowed, since: start),
        ]
        #expect(limit.nextDeadline(entries: entries, seenRunning: nil) == later.addingTimeInterval(300))
        #expect(limit.nextDeadline(entries: entries, seenRunning: start) == start.addingTimeInterval(300))
        #expect(limit.nextDeadline(entries: [:], seenRunning: later) == later.addingTimeInterval(300))
        #expect(limit.nextDeadline(entries: [:], seenRunning: nil) == nil)
    }

    @Test func changingOtherChoicesCannotExtendADeadline() throws {
        try withSettings { settings, defaults in
            #expect(!settings.hasTimeLimits)
            var choices = PermissionProfile(limitMinutes: 5)
            settings.setProfile(choices, for: app.key, now: start)
            #expect(settings.hasTimeLimits)
            #expect(settings.timeLimit(for: helper) == nil)
            choices.internetMinutes = 15
            settings.setProfile(choices, for: app.key, now: start.addingTimeInterval(120))
            settings.setProfile(PermissionProfile(limitMinutes: 60), for: helper.key, now: start)
            settings.revokeAfterLimit = true
            settings.limitMinutes = 240
            let restored = Settings(defaults: defaults)
            let limit = try #require(restored.timeLimit(for: app))
            #expect(limit.deadline(since: .distantPast) == start.addingTimeInterval(300))
            #expect(limit.deadline(for: Entry(access: .allowed, since: start.addingTimeInterval(20))) == start.addingTimeInterval(320))
            #expect(limit.deadline(for: Entry(access: .denied, since: start)) == nil)
            #expect(limit.deadline(for: Entry(access: .allowed)) == nil)
            #expect(restored.timeLimit(for: helper)?.deadline(since: start) == start.addingTimeInterval(3600))
        }
    }

    @Test func changingOrRestoringALimitStartsAFreshIntervalForOneApp() throws {
        try withSettings { settings, defaults in
            settings.revokeAfterLimit = true
            let original = try #require(settings.timeLimit(for: helper))
            let later = original.start.addingTimeInterval(100)
            settings.setProfile(PermissionProfile(limitMinutes: 5), for: app.key, now: original.start)
            settings.setProfile(PermissionProfile(limitMinutes: 15), for: app.key, now: later)
            #expect(settings.timeLimit(for: app) == AccessLimit(minutes: 15, start: later))
            let reset = later.addingTimeInterval(10)
            settings.setProfile(PermissionProfile(), for: app.key, now: reset)
            let restored = Settings(defaults: defaults)
            #expect(restored.profiledClients.isEmpty)
            #expect(restored.timeLimit(for: app) == AccessLimit(minutes: 30, start: reset))
            #expect(restored.timeLimit(for: helper) == original)
            restored.revokeAfterLimit = false
            #expect(restored.timeLimit(for: app) == nil)
        }
    }

    @Test func requestsUseTheShortestApplicableTimerAndNeverIncreaseTheRequest() throws {
        try withSettings { settings, _ in
            settings.setProfile(PermissionProfile(localNetworkMinutes: 30, internetMinutes: 5), for: app.key)
            settings.setProfile(PermissionProfile(localNetworkMinutes: 15), for: helper.key)
            let both = [helper.key, app.key]
            #expect(settings.requestMinutes(60, for: both, pane: .localNetwork) == 15)
            #expect(settings.requestMinutes(60, for: both, pane: .internet) == 5)
            #expect(settings.requestMinutes(3, for: both, pane: .internet) == 3)
            #expect(settings.requestMinutes(60, for: [helper.key], pane: .internet) == 60)
            #expect(settings.requestMinutes(60, for: [app.key], pane: .localNetwork) == 30)
            #expect(settings.profile(for: app.key).networkMinutes(.screenRecording) == nil)
            #expect(settings.localNetworkBlocked.isEmpty)
            #expect(settings.internetLimited.isEmpty)
        }
    }

    @Test func invalidTimersStayBoundedAndDoNotBecomeOngoing() throws {
        try withSettings { settings, defaults in
            settings.setProfile(PermissionProfile(limitMinutes: Int.max, localNetworkMinutes: -1, internetMinutes: 0),
                                for: app.key)
            let restored = Settings(defaults: defaults)
            #expect(restored.timeLimit(for: app)?.minutes == 240)
            #expect(restored.profile(for: app.key).localNetworkMinutes == 1)
            #expect(restored.profile(for: app.key).internetMinutes == 1)
        }
    }

    @Test func standaloneCLISavesProfilesAndIgnoresAppQuit() throws {
        try withSettings { settings, defaults in
            let cli = Client.cli("cli:codex")
            let choices = PermissionProfile(revokeOnSleepOrLock: true, limitMinutes: 15, localNetworkMinutes: 5)
            settings.setProfile(choices, for: cli.key, now: start)
            let restored = Settings(defaults: defaults)
            #expect(restored.profiledClients.contains(cli))
            #expect(restored.timeLimit(for: cli) == AccessLimit(minutes: 15, start: start))
            #expect(restored.shouldRevoke(cli, on: .sleepOrLock))
            #expect(restored.shouldRevoke(cli, on: .manual))
            #expect(!restored.shouldRevoke(cli, on: .quit(vendor: "com.openai")))
            // Its own stopping is its quit, when the profile or Settings says to act on it.
            #expect(!restored.shouldRevoke(cli, on: .quit(vendor: "cli:codex")))
            restored.revokeOnQuit = true
            #expect(restored.shouldRevoke(cli, on: .quit(vendor: "cli:codex")))
            #expect(!restored.shouldRevoke(.cli("cli:gemini"), on: .quit(vendor: "cli:codex")))
        }
    }
}

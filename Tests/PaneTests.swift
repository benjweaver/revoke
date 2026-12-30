import Foundation
import Testing

/// The columns, how entries from the privacy database add up to one switch, and what an
/// app can ask for that Revoke can't see.
struct PaneTests {
    @Test func everyAccessColumnCanBeRevoked() {
        for pane in Pane.access {
            // Each is a TCC service tccutil can reset, or one of Revoke's own.
            #expect(!pane.tccutilServices.isEmpty || [.localNetwork, .links].contains(pane), "\(pane)")
        }
        #expect(!Pane.access.contains(.running))
        #expect(Pane.other.tccService == nil)
        #expect(Set(Pane.other.tccutilServices) == Set(OtherAccess.allCases.flatMap(\.tccutilServices)))
        #expect(Pane.other.tccutilServices.contains("AppleEvents"))
    }

    @Test func deviceControlCoversPostEvent() {
        // System Settings lists posting synthetic clicks and keys under Accessibility.
        #expect(Pane.deviceControl.tccutilServices.contains("PostEvent"))
        #expect(Pane.deviceControl.tccService == "kTCCServiceAccessibility")
        #expect(Pane.pane(forTCCService: "kTCCServicePostEvent") == .deviceControl)
        #expect(Pane.pane(forTCCService: "kTCCServiceAccessibility") == .deviceControl)
        #expect(Pane.pane(forTCCService: "kTCCServiceListenEvent") == .inputMonitoring)
        #expect(Pane.pane(forTCCService: "kTCCServiceCamera") == nil)
        let others = Set(OtherAccess.allCases.flatMap(\.tccutilServices))
        #expect(others.isDisjoint(with: Pane.deviceControl.tccutilServices))
        for service in ["SystemPolicyAppData", "SystemPolicySysAdminFiles", "DeveloperTool", "BluetoothAlways",
                        "SpeechRecognition", "RemoteDesktop"] {
            #expect(others.contains(service), "\(service)")
        }
    }

    @Test func scopedServicesFollowTheOS() {
        #expect(Pane.controlServices(scoped: false) == ["Accessibility", "PostEvent"])
        #expect(Pane.controlServices(scoped: true) == ["Accessibility", "PostEvent", "AccessibilityPerTarget"])
        #expect(Pane.pane(forTCCService: "kTCCServiceAccessibilityPerTarget") == (Pane.supportsScopedAccess ? .deviceControl : nil))
        #expect(OtherAccess.files.tccutilServices.contains("SystemPolicyPrivateFolders") == Pane.supportsScopedAccess)
        #expect(!Pane.fullDiskAccess.tccutilServices.contains("SystemPolicyPrivateFolders"))
        #expect((Pane.deviceControl.scopedGuidance != nil) == Pane.supportsScopedAccess)
        #expect(Pane.screenRecording.scopedGuidance == nil)
        #expect(Client.bundle("com.openai.sky.dive").vendor == "com.openai")
    }

    @Test func limitedAccessSurvivesDenialsButNeverMasksABroaderGrant() {
        let client = Client.bundle("org.example.app")
        let limited = Entry(access: .allowed, isLimited: true)
        let full = Entry(access: .allowed)
        let denied = Entry(access: .denied)
        for records in [[denied, limited], [limited, denied], [limited, limited], [full, limited], [limited, full]] {
            var snapshot = Snapshot()
            for entry in records { snapshot.add(entry, for: client, .deviceControl) }
            #expect(snapshot.entries[client]?[.deviceControl] == (records.contains(full) ? full : limited))
        }
    }

    @Test func personalDataResetsAreIndependent() {
        let services: [(String, OtherAccess, [String])] = [
            ("NSContactsUsageDescription", .contacts, ["AddressBook"]),
            ("NSCalendarsWriteOnlyAccessUsageDescription", .calendars, ["Calendar"]),
            ("NSRemindersFullAccessUsageDescription", .reminders, ["Reminders"]),
            ("NSPhotoLibraryAddUsageDescription", .photos, ["Photos", "PhotosAdd"]),
        ]
        for (key, item, expected) in services {
            let declared = OtherAccess.askable(info: [key: ""], entitlements: [:])
            #expect(declared.filter { $0.usageKeys != nil } == [item])
            #expect(item.tccutilServices == expected)
        }
        #expect(OtherAccess.askable(info: ["NSPhotoLibraryUsageDescription": ""], entitlements: [:]).contains(.photos))
    }

    /// Nothing announces a CLI exiting, so Revoke compares one look at the processes
    /// with the next. A developer has quit once nothing of theirs is left.
    @Test func aDeveloperHasQuitOnceItsLastCLIStopsAndNoAppIsOpen() {
        func stopped(_ ended: Set<String>, running: Set<String> = [], open: Set<String> = []) -> [String] {
            Client.vendorsThatStopped(ended: ended, running: running, openAppVendors: open).map { "\($0.vendor)<-\($0.id)" }
        }
        // A standalone CLI is its own developer.
        #expect(stopped(["cli:codex"]) == ["cli:codex<-cli:codex"])
        #expect(stopped(["cli:codex", "cli:gemini"], running: ["cli:agy"]) == ["cli:codex<-cli:codex", "cli:gemini<-cli:gemini"])
        // Claude Code shares Anthropic with Claude: `claude` exiting in a terminal is
        // Anthropic quitting, unless Claude is open.
        #expect(stopped(["com.anthropic.claude-code"]) == ["com.anthropic<-com.anthropic.claude-code"])
        #expect(stopped(["com.anthropic.claude-code"], open: ["com.anthropic"]).isEmpty)
        #expect(stopped(["com.anthropic.claude-code"], open: ["com.openai"]) == ["com.anthropic<-com.anthropic.claude-code"])
        // T3 Code's background service stopping, with T3 Code closed.
        #expect(stopped(["com.t3tools.t3code"], running: ["com.anthropic.claude-code"]) == ["com.t3tools.t3code<-com.t3tools.t3code"])
        #expect(stopped(["com.t3tools.t3code"], open: ["com.t3tools.t3code"]).isEmpty)
        // Still running isn't stopped, and nothing ended means nobody quit.
        #expect(stopped(["cli:codex"], running: ["cli:codex"]).isEmpty)
        #expect(stopped([], running: ["cli:codex"]).isEmpty)
    }

    @Test func codingAgentsAreWatchedWhateverTheirBundleIDLooksLike() {
        // Cursor ships under a ToDesktop ID; Grok Bot is made by Anysphere.
        // DeepSeek's current app is com.deepseek.dsh; older builds were com.deepseek.harness.
        for id in ["com.todesktop.230313mzl4w4u92", "co.anysphere.cursor", "com.anysphere.sand", "com.microsoft.VSCode", "com.openai.codex",
                   "dev.zed.Zed", "dev.zed.Zed-Preview", "dev.kiro.desktop", "com.trae.app", "cn.trae.app",
                   "com.google.antigravity", "com.google.antigravity-ide", "com.exafunction.windsurf",
                   "com.deepseek.dsh", "com.deepseek.harness", "com.tencent.codebuddy", "com.tencent.codebuddycn",
                   "ai.factory.desktop", "com.electron.factory",
                   "ai.opencode.desktop",
                   "com.t3tools.t3code", "com.t3tools.t3code.dev", "com.t3tools.T3Code"] {
            #expect(Client.bundle(id).vendor.map(Client.watchedVendors.contains) == true, "\(id)")
        }
        // Helpers belong to the app. Other apps from the same shared prefix do not.
        #expect(Client.bundle("com.todesktop.230313mzl4w4u92.helper").vendor == "com.todesktop.230313mzl4w4u92")
        #expect(Client.bundle("com.google.antigravity.helper.GPU").vendor == "com.google.antigravity")
        #expect(Client.bundle("com.microsoft.VSCode.helper").vendor == "com.microsoft.vscode")
        #expect(Client.bundle("ai.opencode.desktop.helper.GPU").vendor == "ai.opencode.desktop")
        #expect(Client.bundle("com.t3tools.t3code.helper").vendor == "com.t3tools.t3code")
        #expect(Client.bundle("com.t3tools.t3code.helper.GPU").vendor == "com.t3tools.t3code")
        #expect(Client.bundle("com.t3tools.t3code.dev.helper").vendor == "com.t3tools.t3code.dev")
        #expect(Client.bundle("com.deepseek.dsh").vendor == Client.bundle("com.deepseek.harness").vendor)
        #expect(Client.bundle("com.todesktop.other").vendor.map(Client.watchedVendors.contains) == false)
        #expect(Client.bundle("com.google.Chrome").vendor.map(Client.watchedVendors.contains) == false)
        #expect(Client.bundle("com.tencent.xin").vendor.map(Client.watchedVendors.contains) == false)
        #expect(Client.bundle("com.t3tools.other").vendor.map(Client.watchedVendors.contains) == false)
        // Grok Bot's computer use helper has a bundle ID outside Grok Bot's. It's watched
        // with Grok Bot, and Cursor, which shares the prefix, keeps a vendor of its own.
        #expect(Client.bundle("co.anysphere.grok-bot-computer-use").vendor == Client.bundle("com.anysphere.sand").vendor)
        #expect(Client.bundle("co.anysphere.grok-bot-computer-use").vendor.map(Client.watchedVendors.contains) == true)
        #expect(Client.bundle("co.anysphere.cursor").vendor != Client.bundle("com.anysphere.sand").vendor)
        #expect(Client.bundle("co.anysphere.other").vendor.map(Client.watchedVendors.contains) == false)
        // Devin Computer Use ships inside Devin Desktop, which still has Windsurf's bundle ID.
        #expect(Client.bundle("ai.cognition.computer-use").vendor == Client.bundle("com.exafunction.windsurf").vendor)
        #expect(Client.bundle("ai.cognition.computer-use").vendor.map(Client.watchedVendors.contains) == true)
        #expect(Client.bundle("ai.cognition.other").vendor.map(Client.watchedVendors.contains) == false)
        // Standalone CLIs are watched by their own cli: vendor key; unknown cli: keys are not.
        #expect(Client.cli("cli:codex").vendor.map(Client.watchedVendors.contains) == true)
        #expect(Client.cli("cli:agy").vendor.map(Client.watchedVendors.contains) == true)
        #expect(Client(key: "cli:codex") == .cli("cli:codex"))
        #expect(Client.cli("cli:codex").bundleID == nil)
        #expect(Client.cli("cli:codex").filterKey == "cli:codex")
        #expect(Client.cli("cli:unknown").vendor.map(Client.watchedVendors.contains) == false)
        // Single apps are their own vendor, so quitting one doesn't revoke the rest.
        #expect(Client.bundle("com.microsoft.VSCode").vendor != Client.bundle("com.microsoft.Word").vendor)
        #expect(Client.bundle("com.google.antigravity").vendor != Client.bundle("com.google.antigravity-ide").vendor)
        #expect(Client.bundle("dev.zed.Zed").vendor != Client.bundle("dev.zed.Zed-Preview").vendor)
        #expect(Client.bundle("com.t3tools.t3code").vendor != Client.bundle("com.t3tools.t3code.dev").vendor)
    }

    @Test func anAllowedEntryWinsAndCountsFromTheEarliest() {
        let early = Date(timeIntervalSince1970: 1000)
        let late = Date(timeIntervalSince1970: 2000)
        let claude = Client.bundle("com.anthropic.claudefordesktop")
        var snapshot = Snapshot()
        snapshot.add(Entry(access: .denied, since: early), for: claude, .deviceControl)
        snapshot.add(Entry(access: .allowed, since: late), for: claude, .deviceControl)
        snapshot.add(Entry(access: .allowed, since: early), for: claude, .deviceControl)
        snapshot.add(Entry(access: .denied, since: late), for: claude, .deviceControl)
        #expect(snapshot.entries[claude]?[.deviceControl] == Entry(access: .allowed, since: early))
    }

    @Test func onlyTCCColumnsNeedFullDiskAccess() {
        let snapshot = Snapshot()
        #expect(!snapshot.canRead(.deviceControl) && !snapshot.canRead(.inputMonitoring))
        #expect(snapshot.canRead(.running) && snapshot.canRead(.links) && snapshot.canRead(.other))
    }

    /// What Claude, ChatGPT and Claude Code declared on macOS 27 in October 2026.
    @Test func readsWhatAnAppCanAskFor() {
        let claude = OtherAccess.askable(
            info: ["NSAppleEventsUsageDescription": "", "NSCameraUsageDescription": "", "NSMicrophoneUsageDescription": "",
                   "NSDesktopFolderUsageDescription": ""],
            entitlements: ["com.apple.security.personal-information.photos-library": true])
        #expect(claude == [.automation, .camera, .microphone, .files, .appManagement, .photos,
                           .otherAppsData, .systemFiles, .developerTools, .remoteDesktop])
        let claudeCode = OtherAccess.askable(
            info: ["NSAppleEventsUsageDescription": "", "NSMicrophoneUsageDescription": ""],
            entitlements: ["com.apple.security.automation.apple-events": true])
        #expect(claudeCode == [.automation, .microphone, .files, .appManagement,
                               .otherAppsData, .systemFiles, .developerTools, .remoteDesktop])
        // Any app can ask for files and folders, App Management, and the others without a key.
        #expect(OtherAccess.askable(info: [:], entitlements: [:])
                == [.files, .appManagement, .otherAppsData, .systemFiles, .developerTools, .remoteDesktop])
        #expect(OtherAccess.askable(info: ["NSBluetoothAlwaysUsageDescription": ""], entitlements: [:]).contains(.bluetooth))
        #expect(OtherAccess.askable(info: [:], entitlements: ["com.apple.security.device.bluetooth": true]).contains(.bluetooth))
        #expect(OtherAccess.askable(info: ["NSSpeechRecognitionUsageDescription": ""], entitlements: [:]).contains(.speechRecognition))
        let t3Code = OtherAccess.askable(
            info: ["NSAppleEventsUsageDescription": "", "NSCameraUsageDescription": "",
                   "NSMicrophoneUsageDescription": "", "NSCalendarsUsageDescription": "",
                   "NSBluetoothAlwaysUsageDescription": "", "NSSpeechRecognitionUsageDescription": ""],
            entitlements: ["com.apple.security.automation.apple-events": true,
                           "com.apple.security.device.camera": true,
                           "com.apple.security.device.audio-input": true])
        #expect(t3Code == [.automation, .camera, .microphone, .files, .appManagement, .calendars,
                           .otherAppsData, .systemFiles, .developerTools, .bluetooth, .speechRecognition,
                           .remoteDesktop])
    }

    @Test func rowAllAccessSwitchReflectsRevocableAccessOnly() {
        let claude = Client.bundle("com.anthropic.claudefordesktop")
        #expect(!Pane.hasRevocableAccess(claude, entries: [:], isBlockedFromLocalNetwork: false, filterIsOn: false))
        // No Local Network entry in macOS: the app has the network, and the filter can take it.
        #expect(Pane.hasRevocableAccess(claude, entries: [:], isBlockedFromLocalNetwork: false, filterIsOn: true))
        #expect(!Pane.hasRevocableAccess(claude, entries: [:], isBlockedFromLocalNetwork: true, filterIsOn: true))
        #expect(!Pane.hasRevocableAccess(
            claude, entries: [.localNetwork: Entry(access: .denied)],
            isBlockedFromLocalNetwork: false, filterIsOn: true))
        #expect(Pane.hasRevocableAccess(
            claude, entries: [.fullDiskAccess: Entry(access: .allowed)],
            isBlockedFromLocalNetwork: false, filterIsOn: false))
        #expect(Pane.hasRevocableAccess(
            claude, entries: [.localNetwork: Entry(access: .allowed)],
            isBlockedFromLocalNetwork: false, filterIsOn: true))
        #expect(!Pane.hasRevocableAccess(
            claude, entries: [.localNetwork: Entry(access: .allowed)],
            isBlockedFromLocalNetwork: false, filterIsOn: false))
        #expect(!Pane.hasRevocableAccess(
            claude, entries: [.localNetwork: Entry(access: .allowed)],
            isBlockedFromLocalNetwork: true, filterIsOn: true))
        #expect(!Pane.hasRevocableAccess(
            .path("/usr/local/bin/tool"), entries: [.fullDiskAccess: Entry(access: .allowed)],
            isBlockedFromLocalNetwork: false, filterIsOn: true))
        // Standalone CLIs support revoking Local Network via the filter, never TCC entries.
        #expect(Pane.hasRevocableAccess(
            .cli("cli:codex"), entries: [:], isBlockedFromLocalNetwork: false, filterIsOn: true))
        #expect(!Pane.hasRevocableAccess(
            .cli("cli:codex"), entries: [:], isBlockedFromLocalNetwork: true, filterIsOn: true))
        #expect(!Pane.hasRevocableAccess(
            .cli("cli:codex"), entries: [.fullDiskAccess: Entry(access: .allowed)],
            isBlockedFromLocalNetwork: false, filterIsOn: false))
    }
}

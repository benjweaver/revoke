import Foundation

/// A column in the panel: whether the app is running, a privacy list from System
/// Settings, Links, which is Revoke's own, or the access Revoke can reset but not see.
enum Pane: CaseIterable, Identifiable {
    /// The app, its helpers, or something they started is running.
    case running
    case deviceControl
    case screenRecording
    case inputMonitoring
    case fullDiskAccess
    case localNetwork
    /// The whole internet, or only the app's model provider: Revoke's own, kept by its
    /// network filter.
    case internet
    /// Whether other apps can open the app with a link or a file, or Revoke asks first.
    case links
    /// Automation, the camera and microphone, files and folders, and the rest, which
    /// macOS 27 doesn't let any app see: a menu to reset them rather than a switch.
    case other

    var id: Self { self }

    /// The columns that are access, which Revoke All Watched and the automatic options
    /// take away. Running isn't: stopping apps is Stop App's job. Nor is Internet: an
    /// agent kept to its model can't search or fetch, so that's a choice per app, not
    /// something a revocation does while nobody's looking.
    static let access = allCases.filter { $0 != .running && $0 != .internet }

    /// Whether an app or CLI has any access switch on that Revoke can turn off.
    static func hasRevocableAccess(
        _ client: Client, entries: [Pane: Entry], isBlockedFromLocalNetwork: Bool, filterIsOn: Bool
    ) -> Bool {
        guard client.filterKey != nil else { return false }
        return access.contains { pane in
            if pane == .localNetwork {
                // As the switch shows it: an app macOS has no Local Network entry for
                // reaches the network all the same, and Revoke can block it.
                return filterIsOn && !isBlockedFromLocalNetwork
                    && entries[.localNetwork].map { $0.access == .allowed } ?? true
            }
            return client.bundleID != nil && entries[pane]?.access == .allowed
        }
    }

    /// Access that lets an app control the Mac or see what's on it. These open the menu
    /// bar lock, and list apps you don't watch under other apps with access.
    static let control: [Pane] = [.deviceControl, .screenRecording, .inputMonitoring]

    /// macOS 27 renamed Accessibility to Device Control and Data Access.
    private static let isRenamed = ProcessInfo.processInfo.isOperatingSystemAtLeast(
        OperatingSystemVersion(majorVersion: 27, minorVersion: 0, patchVersion: 0))

    /// macOS 27.3 moved general automation out of the list for assistive apps.
    static let supportsScopedAccess = ProcessInfo.processInfo.isOperatingSystemAtLeast(
        OperatingSystemVersion(majorVersion: 27, minorVersion: 3, patchVersion: 0))

    var scopedGuidance: String? {
        guard Self.supportsScopedAccess else { return nil }
        switch self {
        case .deviceControl:
            return "Select Choose Apps and add only the app you want controlled. Choose Ask First for that app. Leave Control Your Entire Mac and All Apps off."
        case .fullDiskAccess:
            return "Select Choose Folders and add only the project folder. Leave Full Disk Access off."
        default: return nil
        }
    }

    var title: String {
        switch self {
        case .running: "Running"
        case .deviceControl:
            Self.supportsScopedAccess ? "System & App Protection Override"
                : Self.isRenamed ? "Device Control and Data Access" : "Accessibility"
        case .screenRecording: "Screen & System Audio Recording"
        case .inputMonitoring: "Input Monitoring"
        case .fullDiskAccess: "Full Disk Access"
        case .localNetwork: "Local Network"
        case .internet: "Internet"
        case .links: "Links"
        case .other: "Other access"
        }
    }

    var shortTitle: String {
        switch self {
        case .running: "Running"
        case .deviceControl: Self.isRenamed ? "Device Control" : "Accessibility"
        case .screenRecording: "Screen & Audio"
        case .inputMonitoring: "Input"
        case .fullDiskAccess: "Full Disk"
        case .localNetwork: "Local Network"
        case .internet: "Internet"
        case .links: "Links"
        case .other: "Other"
        }
    }

    /// What the access lets an app do, for the column's tooltip.
    var explanation: String {
        switch self {
        case .running:
            "\(title): the app, its helpers, or something they started, such as an agent's shells and tools, is running. Off stops all of it."
        case .deviceControl:
            Self.supportsScopedAccess
                ? "\(title) lets an app control selected apps or the entire Mac. Check each target in System Settings."
                : "\(title) lets the app click, type, and read what's on screen in other apps."
        case .screenRecording:
            "\(title): lets the app see your screen and hear what your Mac plays."
        case .inputMonitoring:
            "\(title): lets the app see every key you press and every click, in any app."
        case .fullDiskAccess:
            "\(title): lets the app read and change all your files, including Mail, Messages, Safari, and other apps' data."
        case .localNetwork:
            "\(title): lets the app reach devices on your network, such as routers, printers, and other computers, and lets them reach it."
        case .internet:
            "\(title): lets the app reach anywhere on the internet. Off, Revoke keeps it to its model provider's own hosts, and the ones you add in Settings, so it can't fetch from or post to anywhere else."
        case .links:
            "\(title): lets web pages, emails, documents, and other apps open the app with a link or a file, which can carry instructions for it. Off, Revoke asks you first."
        case .other:
            "\(title): Automation, the camera and microphone, files and folders, and more. macOS keeps these where only Apple's own software can see them, so Revoke can't show them, but it can reset them: the app asks again next time."
        }
    }

    var symbol: String {
        switch self {
        case .running: "play.circle"
        case .deviceControl: "cursorarrow.rays"
        case .screenRecording: "rectangle.dashed.badge.record"
        case .inputMonitoring: "keyboard"
        case .fullDiskAccess: "internaldrive"
        case .localNetwork: "network"
        case .internet: "globe"
        case .links: "link"
        case .other: "ellipsis.circle"
        }
    }

    /// The service name in the system's TCC database. Running, Local Network and Links
    /// aren't part of TCC, and Other's services are in each user's database.
    var tccService: String? {
        switch self {
        case .deviceControl: "kTCCServiceAccessibility"
        case .screenRecording: "kTCCServiceScreenCapture"
        case .inputMonitoring: "kTCCServiceListenEvent"
        case .fullDiskAccess: "kTCCServiceSystemPolicyAllFiles"
        case .running, .localNetwork, .internet, .links, .other: nil
        }
    }

    /// Further services in the system's TCC database that System Settings lists under
    /// the same column. Posting synthetic clicks and keys (PostEvent) is in the
    /// Accessibility list, so Device Control reads and resets it too.
    var extraTCCServices: [String] {
        switch self {
        case .deviceControl: Self.controlServices(scoped: Self.supportsScopedAccess).dropFirst().map { "kTCCService" + $0 }
        default: []
        }
    }

    /// The column a service in the system's TCC database belongs to.
    static func pane(forTCCService service: String) -> Pane? {
        allCases.first { $0.tccService == service || $0.extraTCCServices.contains(service) }
    }

    static func controlServices(scoped: Bool) -> [String] {
        scoped ? ["Accessibility", "PostEvent", "AccessibilityPerTarget"] : ["Accessibility", "PostEvent"]
    }

    /// The names `tccutil reset` takes. System Settings lists System Audio Recording
    /// Only in the screen recording pane, so revoking screen recording revokes both.
    var tccutilServices: [String] {
        switch self {
        case .deviceControl: Self.controlServices(scoped: Self.supportsScopedAccess)
        case .screenRecording: ["ScreenCapture", "AudioCapture"]
        case .inputMonitoring: ["ListenEvent"]
        case .fullDiskAccess: ["SystemPolicyAllFiles"]
        case .other: OtherAccess.allCases.flatMap(\.tccutilServices)
        case .running, .localNetwork, .internet, .links: []
        }
    }

    /// Opens the pane in System Settings. macOS 27 has no link to Local Network, so
    /// that one lands on Privacy & Security, a click away.
    var settingsURL: URL? {
        let anchor = switch self {
        case .deviceControl: "Privacy_Accessibility"
        case .screenRecording: "Privacy_ScreenCapture"
        case .inputMonitoring: "Privacy_ListenEvent"
        case .fullDiskAccess: "Privacy_AllFiles"
        case .localNetwork: "Privacy_LocalNetwork"
        case .other: ""
        case .running, .internet, .links: nil as String?
        }
        guard let anchor else { return nil }
        return URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)")!
    }

    /// The app may not declare a Photos usage key. The system list is the
    /// place to review it without resetting any previous denial.
    static let photosURL =
        URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Photos")!

    static let fullDiskAccessURL =
        URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!
}

/// Access macOS keeps in each user's privacy database. macOS 27 keeps that where only
/// Apple's own software can read it (tccd answers other apps only with a private
/// entitlement), so Revoke can't show who has these, but `tccutil` resets them.
enum OtherAccess: CaseIterable, Identifiable {
    /// Controlling other apps with Apple events, as AppleScript does.
    case automation
    case camera
    case microphone
    /// Desktop, Documents and Downloads, and network and removable volumes.
    case files
    /// Changing or deleting other apps.
    case appManagement
    case contacts, calendars, reminders, photos
    /// Reading and changing the data other apps keep.
    case otherAppsData
    /// Changing system administration files.
    case systemFiles
    /// Running code the system would otherwise stop, and debugging other processes.
    case developerTools
    case bluetooth
    case speechRecognition
    /// Controlling the Mac the way Remote Management and screen sharing do.
    case remoteDesktop

    var id: Self { self }

    var title: String {
        switch self {
        case .automation: "Automation"
        case .camera: "Camera"
        case .microphone: "Microphone"
        case .files: "Files & Folders"
        case .appManagement: "App Management"
        case .contacts: "Contacts"
        case .calendars: "Calendars"
        case .reminders: "Reminders"
        case .photos: "Photos"
        case .otherAppsData: "Other Apps' Data"
        case .systemFiles: "System Administration Files"
        case .developerTools: "Developer Tools"
        case .bluetooth: "Bluetooth"
        case .speechRecognition: "Speech Recognition"
        case .remoteDesktop: "Remote Desktop"
        }
    }

    /// What it lets an app do, for the menu's tooltip.
    var explanation: String {
        switch self {
        case .automation: "Lets the app control other apps with Apple events, as AppleScript does: Terminal, Finder, Mail, System Events, and anything else you allowed. Resetting it clears every app it was allowed to control."
        case .camera: "Lets the app use the camera."
        case .microphone: "Lets the app use the microphone."
        case .files: "Lets the app read and change what's in Desktop, Documents, and Downloads, and on network and removable volumes."
        case .appManagement: "Lets the app change or delete other apps, Revoke included."
        case .contacts: "Resets access to your contacts."
        case .calendars: "Resets access to your calendars."
        case .reminders: "Resets access to your reminders."
        case .photos: "Resets photo library access, including adding photos. The app can ask again. Screen Recording can still see photos on screen."
        case .otherAppsData: "Lets the app read and change the data other apps keep in their own folders, without asking you each time."
        case .systemFiles: "Lets the app change system administration files, such as the ones that set up users and network services."
        case .developerTools: "Lets the app run code the system would normally stop and attach to other processes to debug them."
        case .bluetooth: "Lets the app connect to Bluetooth devices."
        case .speechRecognition: "Lets the app send what it hears to Apple's speech recognition."
        case .remoteDesktop: "Lets the app control this Mac the way Remote Management and screen sharing do."
        }
    }

    var tccutilServices: [String] {
        switch self {
        case .automation: ["AppleEvents"]
        case .camera: ["Camera"]
        case .microphone: ["Microphone"]
        case .files: ["SystemPolicyDesktopFolder", "SystemPolicyDocumentsFolder", "SystemPolicyDownloadsFolder",
                      "SystemPolicyNetworkVolumes", "SystemPolicyRemovableVolumes"]
            + (Pane.supportsScopedAccess ? ["SystemPolicyPrivateFolders"] : [])
        case .appManagement: ["SystemPolicyAppBundles"]
        case .contacts: ["AddressBook"]
        case .calendars: ["Calendar"]
        case .reminders: ["Reminders"]
        case .photos: ["Photos", "PhotosAdd"]
        case .otherAppsData: ["SystemPolicyAppData"]
        case .systemFiles: ["SystemPolicySysAdminFiles"]
        case .developerTools: ["DeveloperTool"]
        case .bluetooth: ["BluetoothAlways"]
        case .speechRecognition: ["SpeechRecognition"]
        case .remoteDesktop: ["RemoteDesktop"]
        }
    }

    /// The Info.plist keys that show an app can ask for it. macOS turns an app down, or
    /// stops it, when it asks without one. Any app can ask for files and folders, App
    /// Management, other apps' data, system administration files, developer tools, and
    /// remote desktop, which have no key.
    var usageKeys: [String]? {
        switch self {
        case .automation: ["NSAppleEventsUsageDescription"]
        case .camera: ["NSCameraUsageDescription"]
        case .microphone: ["NSMicrophoneUsageDescription"]
        case .files, .appManagement, .otherAppsData, .systemFiles, .developerTools, .remoteDesktop: nil
        case .bluetooth: ["NSBluetoothAlwaysUsageDescription"]
        case .speechRecognition: ["NSSpeechRecognitionUsageDescription"]
        case .contacts: ["NSContactsUsageDescription"]
        case .calendars: ["NSCalendarsUsageDescription", "NSCalendarsFullAccessUsageDescription",
                          "NSCalendarsWriteOnlyAccessUsageDescription"]
        case .reminders: ["NSRemindersUsageDescription", "NSRemindersFullAccessUsageDescription"]
        case .photos: ["NSPhotoLibraryUsageDescription", "NSPhotoLibraryAddUsageDescription"]
        }
    }

    /// The hardened runtime's entitlements that let an app ask for it, which an app
    /// can have without the Info.plist key.
    var entitlementPrefixes: [String] {
        switch self {
        case .automation: ["com.apple.security.automation.apple-events"]
        case .camera: ["com.apple.security.device.camera"]
        case .microphone: ["com.apple.security.device.audio-input", "com.apple.security.device.microphone"]
        case .files, .appManagement, .otherAppsData, .systemFiles, .developerTools, .remoteDesktop: []
        case .bluetooth: ["com.apple.security.device.bluetooth"]
        case .speechRecognition: []
        case .contacts: ["com.apple.security.personal-information.addressbook"]
        case .calendars, .reminders: ["com.apple.security.personal-information.calendars"]
        case .photos: ["com.apple.security.personal-information.photos-library"]
        }
    }

    /// What an app can ask for, from its Info.plist and entitlements.
    static func askable(info: [String: Any], entitlements: [String: Any]) -> [OtherAccess] {
        allCases.filter { access in
            guard let keys = access.usageKeys else { return true }
            return keys.contains { info[$0] != nil } || access.entitlementPrefixes.contains { entitlements[$0] as? Bool == true }
        }
    }
}

/// An app, known coding-agent CLI, or tool as macOS's privacy lists record it.
enum Client: Hashable {
    /// An app, by bundle ID. `tccutil` can revoke these.
    case bundle(String)
    /// A known standalone coding-agent CLI, by its `cli:` identifier from `AgentCLI`.
    /// Revoke watches, stops, and filters these, while `tccutil` stays bundle-only.
    case cli(String)
    /// A command-line tool without a bundle or known CLI entry, by executable path.
    /// Only System Settings can change these.
    case path(String)

    /// How settings store the client: paths start with a slash, CLIs with `cli:`,
    /// bundle IDs never do.
    init(key: String) {
        if key.hasPrefix("/") { self = .path(key) }
        else if key.hasPrefix(AgentCLI.prefix) { self = .cli(key) }
        else { self = .bundle(key) }
    }

    var key: String {
        switch self {
        case .bundle(let id), .cli(let id): id
        case .path(let path): path
        }
    }

    var bundleID: String? {
        if case .bundle(let id) = self { id } else { nil }
    }

    /// Identifier shared with the network filter, timers, profiles, and Stop App.
    var filterKey: String? {
        switch self {
        case .bundle(let id), .cli(let id): id
        case .path: nil
        }
    }

    var isCLI: Bool {
        if case .cli = self { true } else { false }
    }

    /// Built-in Internet host vendor override for standalone CLIs.
    var internetVendor: String? {
        if case .cli(let id) = self { AgentCLI.byID[id]?.internetVendor } else { nil }
    }

    /// One of Apple's own apps, by its bundle ID.
    var isApple: Bool { bundleID?.hasPrefix("com.apple.") == true }

    /// Developers whose every app is an agent. A helper such as
    /// "com.deepseek.dsh.helper" belongs with them.
    private static let watchedPrefixes = [
        "com.anthropic", "com.openai", "com.anysphere", "com.deepseek",
    ]
    /// One app each. The bundle ID is the whole vendor, so quitting Cursor doesn't
    /// revoke every other ToDesktop app, and a helper ("….helper") still counts as
    /// that app. Agent extensions run with the editor's own access, so the editor
    /// is the app to watch.
    static let watchedApps = [
        "com.todesktop.230313mzl4w4u92", "co.anysphere.cursor",  // Cursor
        "com.microsoft.VSCode", "com.microsoft.VSCodeInsiders", "com.vscodium",
        "com.exafunction.windsurf",  // Windsurf, now Devin Desktop
        "dev.zed.Zed", "dev.zed.Zed-Preview", "dev.kiro.desktop",
        "com.amazon.codewhisperer",  // Kiro CLI.app, which kept Amazon Q's bundle ID
        "com.trae.app", "cn.trae.app",
        "com.google.antigravity", "com.google.antigravity-ide",
        "com.voideditor.Void", "com.void",  // Void 1.99 is com.void
        "com.tencent.codebuddy", "com.tencent.codebuddycn",
        "ai.factory.desktop", "com.electron.factory",
        // Agent apps.
        "com.github.githubapp",  // GitHub Copilot
        "com.conductor.app",
        "ai.opencode.desktop",
        "com.t3tools.t3code", "com.t3tools.t3code.dev",
    ]
    /// Helpers whose bundle ID isn't under their app's, by the vendor they belong to.
    /// Grok Bot is "com.anysphere.sand", but the helper it controls the Mac through is
    /// "co.anysphere.grok-bot-computer-use", an app of its own that asks for Device
    /// Control and Screen Recording itself. It's watched with Grok Bot and revoked when
    /// Grok Bot quits, as Codex Computer Use is with ChatGPT.
    ///
    /// Devin Computer Use ("ai.cognition.computer-use") is the same kind of helper. It
    /// ships inside Devin Desktop, whose bundle ID is still Windsurf's, and inside the
    /// Devin CLI. It goes with the app, which has a quit for Revoke to act on.
    private static let helperVendors = [
        "co.anysphere.grok-bot-computer-use": "com.anysphere",
        "ai.cognition.computer-use": "com.exafunction.windsurf",
        // Kiro CLI.app's input method, for completions in terminals.
        "com.amazon.inputmethod.codewhisperer": "com.amazon.codewhisperer",
    ]
    /// Company prefixes, single apps, and standalone CLIs, lowercased, for membership tests.
    static let watchedVendors: Set<String> = (watchedPrefixes + watchedApps + AgentCLI.standaloneIDs)
        .reduce(into: []) { $0.insert($1.lowercased()) }
    /// The developer part of a bundle ID: "com.openai" for "com.openai.codex".
    /// The longest watched entry that is this ID, or a prefix of it, wins, so a
    /// helper belongs to its app and two apps that share a company don't share a
    /// vendor unless that company is itself watched. Standalone CLIs are their own vendor.
    var vendor: String? {
        switch self {
        case .bundle(let id):
            let lowered = id.lowercased()
            if let helper = Self.helperVendors.first(where: { lowered == $0.key || lowered.hasPrefix($0.key + ".") }) {
                return helper.value
            }
            let matches = Self.watchedVendors.filter { lowered == $0 || lowered.hasPrefix($0 + ".") }
            if let best = matches.max(by: { $0.count < $1.count }) { return best }
            return lowered.split(separator: ".").prefix(2).joined(separator: ".")
        case .cli(let id):
            return id.lowercased()
        case .path:
            return nil
        }
    }
}

extension Client {
    /// The developers to treat as having quit, when known CLIs have stopped running.
    ///
    /// macOS says when an app quits. Nothing says when `codex` exits in a terminal, or
    /// when T3 Code's background service stops, so Revoke notices they're gone from one
    /// look at the processes to the next. As with apps, a developer has quit once
    /// nothing of theirs is left: none of their other CLIs still running, and none of
    /// their apps open. Each is given with one of the CLIs that stopped, to name.
    static func vendorsThatStopped(ended: Set<String>, running: Set<String>,
                                   openAppVendors: Set<String>) -> [(vendor: String, id: String)] {
        let stillRunning = Set(running.compactMap { Client(key: $0).vendor })
        var stopped: [String: String] = [:]
        for id in ended.sorted() {
            guard let vendor = Client(key: id).vendor, !stillRunning.contains(vendor),
                  !openAppVendors.contains(vendor), stopped[vendor] == nil else { continue }
            stopped[vendor] = id
        }
        return stopped.sorted { $0.key < $1.key }.map { (vendor: $0.key, id: $0.value) }
    }
}

enum Access {
    case allowed
    /// Listed in System Settings but switched off.
    case denied
}

struct Entry: Equatable {
    var access: Access
    /// When the entry last changed, which for an allowed entry is when access was
    /// granted. Only TCC records this.
    var since: Date? = nil
    /// True only when every allowed record in this column is scoped.
    var isLimited = false
    /// Code that ships with macOS, which macOS manages itself.
    var isAppleSystem = false
}

/// The links and file types that open one app.
struct AppLinks: Equatable {
    /// Other apps can open it with these directly.
    var open: [Link] = []
    /// Revoke stands in for these, and asks first.
    var guarded: [Link] = []

    var isEmpty: Bool { open.isEmpty && guarded.isEmpty }
    var all: [Link] { (open + guarded).sorted() }

    mutating func merge(_ other: AppLinks) {
        open = Array(Set(open + other.open)).sorted()
        guarded = Array(Set(guarded + other.guarded)).sorted()
    }
}

/// Everything Revoke could read about the privacy lists at one moment.
struct Snapshot: Equatable {
    var entries: [Client: [Pane: Entry]] = [:]
    var links: [Client: AppLinks] = [:]
    /// An app can have several entries for one column. It has the access if any allows
    /// it, since the earliest of those.
    mutating func add(_ entry: Entry, for client: Client, _ pane: Pane) {
        guard let existing = entries[client]?[pane] else {
            entries[client, default: [:]][pane] = entry
            return
        }
        var merged = existing
        if entry.access == .allowed {
            merged.since = existing.access == .allowed ? [existing.since, entry.since].compactMap { $0 }.min() : entry.since
            merged.isLimited = entry.isLimited && (existing.access != .allowed || existing.isLimited)
            merged.access = .allowed
        }
        merged.isAppleSystem = existing.isAppleSystem && entry.isAppleSystem
        entries[client]?[pane] = merged
    }

    /// Whether Revoke can see a column's entries: TCC's need Full Disk Access.
    func canRead(_ pane: Pane) -> Bool {
        pane.tccService == nil || canReadTCC
    }

    /// False until Revoke has Full Disk Access.
    var canReadTCC = false
    var canReadLocalNetwork = false
}

import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @ObservedObject var settings: Settings
    @ObservedObject var model: AccessModel
    @ObservedObject var filter: NetworkFilter
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?
    @State private var extraHosts = ""
    @State private var visibleHeight = NSScreen.main?.visibleFrame.height ?? .infinity

    var body: some View {
        Form {
            Section {
                if model.snapshot.canReadTCC {
                    Label("Revoke can read the permissions list.", systemImage: "checkmark.circle.fill")
                        .tip("Revoke can read the four macOS privacy columns. Access under Other stays hidden.")
                } else {
                    Text("You can use network controls, link prompts, and resets without Full Disk Access. It lets Revoke read the system list for app control, Screen Recording, Input Monitoring, and Full Disk Access. If you enable it, choose Quit & Reopen.")
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Open Full Disk Access Settings") { NSWorkspace.shared.open(Pane.fullDiskAccessURL) }
                        .tip("Opens Privacy & Security > Full Disk Access in System Settings. Switch Revoke on there.")
                }
            } header: {
                Text("Full Disk Access (optional)")
            }

            Section {
                localNetwork
            } header: {
                Text("Local Network")
            } footer: {
                Text("macOS lets only System Settings change its Local Network switch, so Revoke blocks the traffic itself, with a network filter like LuLu's. Revoked apps can't connect to devices on your network, commands they start included, and those devices can't connect to them, but the apps still reach the internet and servers on this Mac. Bonjour discovery isn't blocked, because macOS does it on the app's behalf.")
                    .foregroundStyle(.secondary)
            }

            Section {
                TextField("Other hosts to allow", text: $extraHosts, prompt: Text("proxy.example.com, models.example.org"))
                    .onSubmit { saveExtraHosts() }
                    .tip("Hosts every limited app may reach besides its developer's own, such as a proxy or a model you host. Subdomains count. Press Return to save.")
                Toggle("Limit the internet when access is revoked", isOn: $settings.revokeLimitsInternet)
                    .tip("By default, Revoke, Revoke All Watched, and the automatic options also switch Internet off, keeping each app to its developer's hosts and the ones above. Switch Internet back on in the panel.")
                if extraHosts != settings.extraInternetHosts.joined(separator: ", ") {
                    Button("Save Hosts") { saveExtraHosts() }
                        .tip("Saves the list. Anything that isn't a host name with a dot in it is left out.")
                }
            } header: {
                Text("Internet")
            } footer: {
                Text("Switch an app's Internet off in the panel and the network filter drops its connections to the internet, commands it starts included, except to its developer's own hosts (Anthropic's for Claude, OpenAI's for ChatGPT) and the ones here. The local network keeps its own switch. Revoking leaves Internet as it is unless you choose otherwise above or in an app’s profile, though it always ends the whole internet given for a while. A change to the hosts applies the next time you switch an app's Internet off. The filter goes by the host name a connection gives, which stops an agent that was talked into visiting a site, not one built to lie about where it's going.")
                    .foregroundStyle(.secondary)
            }

            Section {
                Text("Web pages, emails, and documents can open an agent with a link (claude://, codex://, claude-cli://, cursor://, antigravity://, dsh://, t3code://) or a file (.skill), carrying instructions for it, even while it's quit. Switch an app's Links off in the panel and macOS opens Revoke instead, which shows you the link and opens the app only if you say yes.")
                    .fixedSize(horizontal: false, vertical: true)
                Button("Give All Links Back") { model.giveAllLinksBack() }
                    .disabled(settings.linksBlocked.isEmpty && settings.linkOwners.isEmpty)
                    .tip("Makes each app the handler for its own links and files again, as before Revoke stood in. Do this before deleting Revoke.")
            } header: {
                Text("Links")
            } footer: {
                Text("Link schemes change hands without a word. macOS asks you to confirm each file type, when Revoke takes it and when it gives it back, so the automatic options leave file types alone.")
                    .foregroundStyle(.secondary)
            }

            Section {
                Toggle("When a watched app quits", isOn: $settings.revokeOnQuit)
                    .tip("When the last open app from a developer quits, or a watched CLI or background service stops running, revoke access for that developer’s watched apps unless their profiles opt out.")
                Toggle("After a time limit", isOn: $settings.revokeAfterLimit)
                    .tip("Revoke a watched app's access once it has had it for the time limit below.")
                Picker("Time limit", selection: $settings.limitMinutes) {
                    ForEach(Settings.timeLimits, id: \.self) { Text(Settings.describe(minutes: $0)).tag($0) }
                }
                .disabled(!settings.revokeAfterLimit)
                .tip("How long a watched app keeps access after it's switched on.")
                Toggle("When the Mac sleeps or the screen locks", isOn: $settings.revokeOnSleepOrLock)
                    .tip("Revoke access when you step away unless an app’s profile opts out.")
            } header: {
                Text("Revoke automatically")
            } footer: {
                Text("These defaults apply to watched apps unless you customize their profiles below. Quit waits for the last watched app from the same developer to close. With none open, it applies when the developer’s last CLI or background service stops running. Automatic revocation also switches Links off and leaves apps running.")
                    .foregroundStyle(.secondary)
            }

            Section {
                ForEach(model.knownClients, id: \.self) { client in
                    HStack {
                        Toggle(isOn: Binding(get: { settings.isWatched(client) },
                                             set: { settings.setWatched(client, $0) })) {
                            HStack(spacing: 8) {
                                Image(nsImage: AppInfo.icon(client)).resizable().frame(width: 18, height: 18).accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(AppInfo.name(client))
                                    if let role = AppInfo.role(client) {
                                        Text(role).font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                            }
                            // In a grouped form the switch doesn't take a label built from
                            // several views as its own: it came out unnamed, with the name
                            // and role as loose text beside it. So the switch is named here
                            // and the text it's drawn with is left out.
                            .accessibilityHidden(true)
                        }
                        .accessibilityLabel(["Watch \(AppInfo.name(client))", AppInfo.role(client)].compactMap { $0 }.joined(separator: ", "))
                        // What's on screen is the name alone, so that's what Voice Control hears.
                        .accessibilityInputLabels([AppInfo.name(client)])
                        .tip(settings.isWatched(client)
                              ? "Watched: Revoke All Watched and the automatic options cover \(AppInfo.name(client)) (\(client.key))."
                              : "Not watched: Revoke lists \(AppInfo.name(client)) (\(client.key)) but leaves its access alone.")
                        if let id = client.filterKey {
                            let custom = settings.profile(for: id) != PermissionProfile()
                            Button(custom ? "Custom…" : "Profile…") { model.profileTarget = ProfileTarget(id: id) }
                                .accessibilityLabel("Permission profile for \(AppInfo.name(client))")
                                .accessibilityValue(custom ? "Custom" : "Defaults")
                                .help("Set network timers and revocation rules for \(AppInfo.name(client)).")
                        }
                    }
                }
            } header: {
                Text("Watched apps")
            } footer: {
                Text("Use Profile to set timers and revocation rules for one app. Revoke All Watched still covers every watched app. Claude, ChatGPT, Cursor, Antigravity, DeepSeek, and the other coding agents and editors Revoke knows are watched unless you switch them off.")
                    .foregroundStyle(.secondary)
            }

            if !settings.hidden.isEmpty {
                Section {
                    ForEach(settings.hiddenClients.sorted { AppInfo.name($0).localizedStandardCompare(AppInfo.name($1)) == .orderedAscending }, id: \.self) { client in
                        HStack(spacing: 8) {
                            Image(nsImage: AppInfo.icon(client)).resizable().frame(width: 18, height: 18).accessibilityHidden(true)
                            Text(AppInfo.name(client))
                            Spacer()
                            Button("Show") { settings.setHidden(client, false) }
                                .accessibilityLabel("Show \(AppInfo.name(client))")
                                .tip("Lists \(AppInfo.name(client)) (\(client.key)) under other apps with access again.")
                        }
                    }
                } header: {
                    Text("Hidden apps")
                } footer: {
                    Text("Hidden from the panel's list of other apps with access. Hiding an app doesn't change its access. Right-click an app in the panel to hide it.")
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                Picker("Menu bar lock opens", selection: $settings.lockFollowsRunningOnly) {
                    Text("While a watched app is running or has access").tag(false)
                    Text("Only while a watched app is running").tag(true)
                }
                .tip("Access means Device Control, Screen Recording, or Input Monitoring. With the lock following running apps only, it closes once every watched app quits or is stopped, even with access left on.")
                // A custom binding rather than onChange, so correcting the toggle after a
                // failure doesn't register or unregister again.
                Toggle("Open at login", isOn: Binding(get: { launchAtLogin }, set: { setLogin($0) }))
                    .tip("Start Revoke in the menu bar when you log in, so it's always watching.")
                if let loginError {
                    Text(loginError).foregroundStyle(.red)
                }
            } footer: {
                Text("Revoke uses Apple's tccutil to revoke Device Control and Screen & System Audio Recording. macOS keeps granting access for System Settings.")
                    .foregroundStyle(.secondary)
            }

            Section {
                Button("Quit Revoke") { NSApp.terminate(nil) }
                    .tip("Quits Revoke. Nothing is stopped or revoked automatically while Revoke isn't running.")
            }

            Section {
                ForEach(Self.cantDo, id: \.self) { line in
                    Text(line).fixedSize(horizontal: false, vertical: true)
                }
            } header: {
                Text("What macOS doesn't let Revoke do")
            }
        }
        .formStyle(.grouped)
        .frame(width: 460, height: PanelLayout.settingsHeight(visibleHeight: visibleHeight))
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            if let screen = NSScreen.main { visibleHeight = screen.visibleFrame.height }
        }
        .sheet(item: $model.profileTarget) { target in
            PermissionProfileView(settings: settings, id: target.id, visibleHeight: visibleHeight)
        }
        // If Revoke relaunched before approval, the original activation callback
        // is gone. Check again when the user returns from System Settings.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            if filter.state == .needsApproval { filter.refresh() }
            launchAtLogin = SMAppService.mainApp.status == .enabled
            if launchAtLogin { loginError = nil }
            model.refresh()
        }
    }

    private func saveExtraHosts() {
        settings.extraInternetHosts = InternetHosts.parse(extraHosts)
        extraHosts = settings.extraInternetHosts.joined(separator: ", ")
    }

    /// The same list as the README's, kept short.
    private static let cantDo = [
        "Only you can grant macOS privacy permissions. Right-click an app in the panel to review its access in System Settings.",
        "Keychain access is separate. Revoke cannot deny access to individual passwords or hide sensitive windows from an app that can record your screen.",
        "Location Services keeps its list where only macOS can read it, and tccutil can't reset it, so Revoke doesn't show or change it.",
        "Open at Login and Allow in the Background are kept where only macOS can change them. Remove an app there in System Settings › General › Login Items & Extensions.",
        "Automation, the camera and microphone, files and folders, and the rest under Other are kept where only Apple's own software can see them. Revoke can reset them, but can't show who has them.",
        "macOS doesn't tell other apps whether an app's window was closed, minimized, or moved to another Space, so Revoke can't stop an app when its last window closes, as Revoke for Windows does. It acts when the app quits.",
        "Stopping an app reaches what it started while they're still its children. A process it left behind, which macOS hands to launchd, can't be traced back to it.",
        "Links only cover what goes through macOS's link and file handling. A process already running as you can start an app directly.",
        "Privacy permissions for command-line tools without a bundle ID can only be changed in System Settings. Revoke still watches, stops, and filters known coding-agent CLIs.",
    ]

    @ViewBuilder
    private var localNetwork: some View {
        switch filter.state {
        case .checking:
            ProgressView().controlSize(.small).tip("Checking the network filter…")
        case .notInstalled:
            Text("Install Revoke's network filter to block Local Network. macOS asks you to allow it.")
                .fixedSize(horizontal: false, vertical: true)
            Button("Install Network Filter") { filter.install() }
                .tip("Installs the system extension that blocks Local Network. macOS asks you to allow it.")
        case .needsApproval:
            Text("Allow Revoke in System Settings > General > Login Items & Extensions, under Network Extensions.")
                .fixedSize(horizontal: false, vertical: true)
            Button("Open Network Extensions") {
                // Straight to the list with Revoke's switch in it. The Login Items pane
                // this used to open leaves the person to find that list themselves.
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.ExtensionsPreferences?extensionPointIdentifier=com.apple.system_extension.network_extension.extension-point")!)
            }
            .tip("Opens the list in System Settings where you allow Revoke's network filter.")
        case .off:
            Text("The network filter is installed but switched off.")
            Button("Turn On") { filter.enable() }
                .tip("Switches the network filter on, so switching off Local Network blocks the app.")
            removeFilter
        case .on:
            Label("Revoke can block Local Network.", systemImage: "checkmark.circle.fill")
                .tip("The network filter is on. Apps with Local Network switched off in the panel can't reach your network.")
            removeFilter
        case .failed(let message):
            Text(message).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            Button("Try Again") { filter.install() }
                .tip("Tries installing the network filter again.")
        }
    }

    /// Before Revoke is deleted, so the system extension goes with it.
    private var removeFilter: some View {
        Button("Remove Network Filter", role: .destructive) { filter.remove() }
            .tip("Uninstalls the filter. Do this before deleting Revoke.")
    }

    private func setLogin(_ wanted: Bool) {
        do {
            if wanted { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = SMAppService.mainApp.status == .requiresApproval
                ? "Allow Revoke in System Settings → General → Login Items." : nil
        } catch {
            loginError = error.localizedDescription
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
        // The message appears under the switch without the focus moving to it.
        if let loginError { Announcement.post(loginError, isUrgent: true) }
    }
}

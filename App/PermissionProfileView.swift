import SwiftUI

struct PermissionProfileView: View {
    @ObservedObject var settings: Settings
    let id: String
    let visibleHeight: CGFloat
    @State private var draft: PermissionProfile
    @Environment(\.dismiss) private var dismiss

    init(settings: Settings, id: String, visibleHeight: CGFloat = .infinity) {
        self.visibleHeight = visibleHeight
        self.settings = settings
        self.id = id
        _draft = State(initialValue: settings.profile(for: id))
    }

    private var client: Client { Client(key: id) }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 10) {
                Image(nsImage: AppInfo.icon(client)).resizable().frame(width: 40, height: 40).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(AppInfo.name(client)).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    Text(id).font(.callout).foregroundStyle(Color.panelSecondary).textSelection(.enabled)
                }
            }
            .padding(.horizontal, 22)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    section("Network access", note: "With the filter on, these timers apply when you lift a block. They also shorten longer requests. Keep On remains available. Saving leaves active network timers alone.") {
                        duration("Local Network", selection: $draft.localNetworkMinutes)
                        duration("Internet", selection: $draft.internetMinutes)
                    }
                    section("When revoking access", note: "Revoke always ends temporary Internet access. Limiting also restricts ongoing access to the app’s provider and your allowed hosts.") {
                        choice("Limit Internet", selection: $draft.revokeLimitsInternet, fallback: settings.revokeLimitsInternet)
                    }
                    section("Automatic revocation", note: automaticNote) {
                        duration("Time limit", selection: $draft.limitMinutes, automatic: true)
                        choice("When the last app quits", selection: $draft.revokeOnQuit, fallback: settings.revokeOnQuit)
                        choice("On sleep or screen lock", selection: $draft.revokeOnSleepOrLock, fallback: settings.revokeOnSleepOrLock)
                    }
                }
                .padding(.horizontal, 22)
            }
            .scrollBounceBehavior(.basedOnSize)
            HStack {
                if draft != PermissionProfile() {
                    Button("Use Defaults") { draft = PermissionProfile() }
                        .help("Reset this app’s choices. Choose Save to apply them.")
                }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    settings.setProfile(draft, for: id)
                    dismiss()
                }
                .buttonStyle(PanelButtonStyle(prominent: true))
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 22)
        }
        .padding(.vertical, 22)
        .frame(width: 468, height: PanelLayout.profileHeight(visibleHeight: visibleHeight))
    }

    private var automaticNote: String {
        if !settings.isWatched(client) {
            return "These three rules are paused until you watch this app in Settings."
        }
        if client.isCLI {
            return "Quit applies when this CLI stops running, which Revoke notices within a few seconds. A new time limit starts when you save. Revoke must be running."
        }
        return "Quit applies when the last watched app from this developer quits, or, with none open, when its last CLI or background service stops running. A new time limit starts when you save. Revoke must be running."
    }

    private func section(_ title: String, note: String, @ViewBuilder rows: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            GroupBox {
                VStack(spacing: 8) { rows() }.padding(6)
            }
            Text(note).font(.callout).foregroundStyle(Color.panelSecondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func choice(_ label: String, selection: Binding<Bool?>, fallback: Bool) -> some View {
        HStack {
            Text(label).accessibilityHidden(true)
            Spacer()
            Picker(label, selection: selection) {
                Text(fallback ? "Default (On)" : "Default (Off)").tag(nil as Bool?)
                Text("On").tag(true)
                Text("Off").tag(false)
            }
            .labelsHidden().accessibilityLabel(label)
        }
    }

    private func duration(_ label: String, selection: Binding<Int?>, automatic: Bool = false) -> some View {
        let fallback = settings.revokeAfterLimit ? Settings.describe(minutes: settings.limitMinutes) : "Off"
        return HStack {
            Text(label).accessibilityHidden(true)
            Spacer()
            Picker(label, selection: selection) {
                Text(automatic ? "Default (\(fallback))" : "Keep On").tag(nil as Int?)
                if automatic { Text("Off").tag(0) }
                ForEach(Settings.timerChoices, id: \.self) { minutes in
                    Text(Settings.describe(minutes: minutes)).tag(minutes)
                }
            }
            .labelsHidden().accessibilityLabel(label)
        }
    }
}

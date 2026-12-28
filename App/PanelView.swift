import SwiftUI

/// The popover under the menu bar icon: one switch per app and privacy list.
struct PanelView: View {
    @ObservedObject var model: AccessModel
    @ObservedObject var settings: Settings
    @ObservedObject var filter: NetworkFilter
    /// Set from the screen the panel opens on: see PanelLayout.width(forScreenWidth:).
    var width: CGFloat = PanelLayout.preferredWidth
    /// The tallest the panel may be on the screen it opens on. Past that it scrolls.
    var maxHeight: CGFloat = .infinity
    let openSettings: () -> Void
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var colorScheme

    /// Past this many rows the list scrolls, so the panel stays on screen.
    private static let rowsBeforeScrolling = 10

    var body: some View {
        // On a screen too short for everything, the whole panel scrolls rather than
        // macOS pushing its top, with the title and Settings, off the screen.
        ViewThatFits(in: .vertical) {
            content
            ScrollView { content }
        }
        .frame(width: width)
        .frame(maxHeight: maxHeight)
        // The popover's own Liquid Glass, as macOS draws it, under a veil of the window's
        // background color. The glass takes its lightness from what's behind the panel
        // (in the light appearance over a dark desktop it went mid-gray, with dark text
        // on it at about 2:1), and macOS has no way for an app to tint a popover's glass
        // or learn how dark it is. The veil is as thin as the measured limits of the glass
        // allow, and keeps the ground within a range the text colors are checked
        // against: see PanelPalette. A solid ground stands in for
        // someone who has asked macOS for less transparency or more contrast.
        .background {
            Color(nsColor: .windowBackgroundColor)
                .opacity(reduceTransparency || contrast == .increased ? 1
                         : PanelPalette.veilOpacity.value(isDark: colorScheme == .dark))
        }
        .tipHost()
    }

    private var content: some View {
        let watched = model.rows(watched: true)
        let others = model.rows(watched: false)
        let leftovers = model.leftoverRows
        return VStack(alignment: .leading, spacing: PanelLayout.sectionSpacing) {
            header(watched + others)
            if !model.snapshot.canReadTCC { fullDiskAccessNotice }
            onForNow

            VStack(alignment: .leading, spacing: PanelLayout.rowSpacing) {
                groupTitles
                columnTitles
                let list = appList(watched: watched, others: others, leftovers: leftovers)
                if watched.count + others.count + leftovers.count > Self.rowsBeforeScrolling {
                    ScrollView { list }.frame(height: 420)
                } else {
                    list
                }
            }
            // Under the switches it explains, and only while there's something to
            // explain. It keeps a section's distance from the last row and sits at the
            // columns' end of the panel: close under the last app's name, it read as a
            // line about that app.
            key(watched: watched, others: others)

            Divider()
            footer
        }
        .padding(PanelLayout.padding)
        // Everything not given a color of its own, in place of the see-through `.primary`.
        .foregroundStyle(Color.panelPrimary)
    }

    /// The two buttons that act on every watched app, with the last thing Revoke did
    /// beside them rather than on a line of its own.
    private var footer: some View {
        HStack(spacing: PanelLayout.rowSpacing) {
            Button("Revoke All Watched") { model.revokeWatched(reason: nil) }
                .buttonStyle(PanelButtonStyle(prominent: true))
                .disabled(model.isRevoking)
                .fixedSize()
                .tip("Switches off every access switch the watched apps have, Links included. Running apps keep going but have to ask again; Stop All Apps stops them.")
            Button("Stop All Apps") { model.stopAll() }
                .buttonStyle(PanelButtonStyle(prominent: false))
                .disabled(model.isRevoking)
                .fixedSize()
                .tip("Stops every watched app, its helpers, and everything they started, such as an agent's shells and tools. The switches stay as they are.")
            if model.isRevoking {
                ProgressView().controlSize(.small).accessibilityLabel("Revoking").tip("Revoking…")
            }
            if let activity = model.lastActivity {
                let time = activity.date.formatted(date: .omitted, time: .shortened)
                Text("\(time) · \(activity.text)")
                    .font(.caption)
                    .foregroundStyle(activity.isError ? Color.panelError : Color.panelSecondary)
                    .multilineTextAlignment(.trailing)
                    .fixedSize(horizontal: false, vertical: true)
                    // Only the color says a line is an error, so VoiceOver says it in words.
                    .accessibilityLabel(activity.isError ? "Failed at \(time): \(activity.text)" : "\(time): \(activity.text)")
                    .tip(activity.isError ? "The last thing Revoke tried failed." : "The last thing Revoke did.")
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.leading, PanelLayout.rowSpacing)
            }
        }
    }

    /// Which columns behave alike, named above them: what only macOS can grant, what
    /// Revoke keeps itself and switches both ways, and what only ever takes away.
    private var groupTitles: some View {
        HStack(alignment: .bottom, spacing: PanelLayout.columnSpacing) {
            Spacer()
            ForEach(PanelLayout.groups, id: \.title) { group in
                if group.title.isEmpty {
                    Color.clear.frame(width: PanelLayout.width(ofColumns: group.columns), height: 1)
                        .accessibilityHidden(true)
                } else {
                    VStack(alignment: .leading, spacing: 4) {
                        // On one line: each note is short enough to sit beside its title.
                        HStack(alignment: .firstTextBaseline, spacing: PanelLayout.groupNoteSpacing) {
                            Text(group.title).font(.caption.weight(.semibold))
                            Text(group.note).font(.caption2).foregroundStyle(Color.panelSecondary)
                        }
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        Rectangle().fill(.separator).frame(height: 1)
                    }
                    .frame(width: PanelLayout.width(ofColumns: group.columns), alignment: .leading)
                    .tip(group.tip)
                    // One heading per group, for VoiceOver's jump between headings.
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isHeader)
                }
            }
        }
    }

    /// The titles sit outside the list so they stay put while it scrolls.
    private var columnTitles: some View {
        // From the top, so a title that takes two lines doesn't push its symbol above
        // the others.
        HStack(alignment: .top, spacing: PanelLayout.columnSpacing) {
            Spacer()
            ForEach(Pane.allCases) { pane in
                columnTitle(symbol: pane.symbol, title: pane.shortTitle, tip: pane.explanation)
            }
            columnTitle(
                symbol: "arrow.uturn.backward", title: "Revoke",
                tip: "Revoke: switches off every access switch the app has, Links included, and resets Other. Running stays as it is.")
        }
    }

    // MARK: - On for now

    /// Start and change timers from now. The shortest choice is useful for
    /// a single download or a quick connection to a device.
    private func durationChoices(_ pane: Pane, for client: Client, replacing end: Date? = nil) -> some View {
        ForEach(Settings.timerChoices, id: \.self) { minutes in
            Button(Settings.describe(minutes: minutes) + (end == nil ? "" : " from now")) {
                model.setTimer(pane, for: client, duration: .timed(minutes), replacing: end)
            }
        }
    }

    /// Flat list of app and permission pairs, so the only submenu is duration.
    private func timerChoices(_ row: Row) -> some View {
        ForEach(row.availableTimers) { pane in
            Menu("\(row.name) · \(pane.title)") {
                durationChoices(pane, for: row.client)
            }
        }
    }

    private struct Allowance: Identifiable {
        let client: Client
        let pane: Pane
        let until: Date
        var id: String { "\(pane.title) \(client.key)" }
    }

    /// Everything that's on only for now, soonest to end first.
    private var allowanceList: [Allowance] {
        let now = model.clock
        let local = model.allowances.localNetwork.map { Allowance(client: Client(key: $0.key), pane: .localNetwork, until: $0.value) }
        let internet = model.allowances.internet.map { Allowance(client: Client(key: $0.key), pane: .internet, until: $0.value) }
        return (local + internet).filter { $0.until > now }.sorted { ($0.until, $0.id) < ($1.until, $1.id) }
    }

    /// Access given for a while sits at the top, where the eye lands, with when it
    /// ends and a way to end it now. With nothing on for now, it isn't there.
    @ViewBuilder
    private var onForNow: some View {
        let list = allowanceList
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                sectionTitle("On for now")
                    .tip("Keep On removes one timer. End Now takes that access back immediately.")
                VStack(spacing: 0) {
                    ForEach(list) { item in
                        if item.id != list.first?.id { Divider() }
                        allowanceRow(item)
                    }
                }
                .background(Color.orange.opacity(0.16), in: RoundedRectangle(cornerRadius: 8))
            }
        }
    }

    private func allowanceRow(_ item: Allowance) -> some View {
        let name = AppInfo.name(item.client)
        let minutes = Allowances.minutesLeft(until: item.until, now: model.clock)
        let end = item.until.formatted(date: .omitted, time: .shortened)
        return HStack(spacing: PanelLayout.rowSpacing) {
            Image(nsImage: AppInfo.icon(item.client))
                .resizable()
                .frame(width: PanelLayout.iconSize, height: PanelLayout.iconSize)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text("\(name) · \(item.pane.title)").fontWeight(.medium)
                    .lineLimit(1).truncationMode(.middle)
                Text("\(Image(systemName: "clock")) Until \(end) · \(Allowances.spoken(minutes: minutes)) left. \(afterward(item))")
                    .font(.caption)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(name), \(item.pane.title), on for now. Until \(end), \(Allowances.spoken(minutes: minutes)) left. \(afterward(item))")
            Menu {
                durationChoices(item.pane, for: item.client, replacing: item.until)
            } label: {
                Text("Change Time")
                    .accessibilityLabel("Change time for \(name)’s \(item.pane.title)")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .disabled(model.isRevoking || !filter.isOn)
            .tip("Set a new duration from now. You can shorten or extend this timer without switching access off.")
            Button("Keep On") { model.setTimer(item.pane, for: item.client, duration: .ongoing, replacing: item.until) }
                .buttonStyle(PanelButtonStyle(prominent: false))
                .disabled(model.isRevoking || !filter.isOn)
                .fixedSize()
                .accessibilityLabel("Keep \(item.pane.title) on for \(name) without a timer")
                .tip("Removes this timer without interrupting access. Your automatic revocation settings still apply.")
            Button("End Now") { model.set(item.pane, on: false, for: item.client) }
                .buttonStyle(PanelButtonStyle(prominent: false))
                .disabled(model.isRevoking || !filter.isOn)
                .fixedSize()
                .accessibilityLabel("End \(item.pane.title) for \(name) now")
                .tip("Takes \(item.pane.title) back from \(name) now, without waiting for \(end).")
        }
        .padding(8)
    }

    /// What Revoke does when the time is up.
    private func afterward(_ item: Allowance) -> String {
        if item.pane == .localNetwork { return "Then Revoke blocks local connections." }
        return "Then the previous internet limit returns."
    }

    /// What a cell's switch shows beyond on and off.
    private func switchKind(_ row: Row, _ pane: Pane) -> AccessSwitchStyle.Kind {
        guard row.isAllowed(pane) else { return .plain }
        if let until = row.allowedUntil(pane), until > model.clock {
            return .timed(Allowances.compact(minutes: Allowances.minutesLeft(until: until, now: model.clock)))
        }
        if row.entries[pane]?.isLimited == true && row.client.bundleID != nil { return .mixed }
        // On, and Revoke can't take it back: only System Settings can.
        let isPrivacy = pane.tccService != nil
        if isPrivacy && (pane.tccutilServices.isEmpty || row.client.bundleID == nil) { return .locked }
        return .plain
    }

    // MARK: - The key

    /// What the shapes in the grid mean, beyond a switch that's on or off: only the
    /// ones showing now, so most of the time it's a few words or nothing at all.
    @ViewBuilder
    private func key(watched: [Row], others: [Row]) -> some View {
        let items = keyItems(watched: watched, others: others)
        if !items.isEmpty {
            HStack(spacing: PanelLayout.sectionSpacing) {
                ForEach(items, id: \.self) { item in
                    HStack(spacing: 4) {
                        keySample(item).scaleEffect(0.8).allowsHitTesting(false).accessibilityHidden(true)
                        Text(item.rawValue)
                    }
                }
            }
            .font(.caption2)
            .foregroundStyle(Color.panelSecondary)
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .trailing)
            // The key explains shapes. VoiceOver hears each switch's state in words, so
            // the key would only be one more stop on the way out of the panel.
            .accessibilityHidden(true)
        }
    }

    private enum KeyItem: String, CaseIterable {
        case timed = "On for now"
        case locked = "Only System Settings can change"
        case mixed = "On for some"
        case unknown = "Unknown"
        case notApplicable = "Doesn't apply"
    }

    @ViewBuilder
    private func keySample(_ item: KeyItem) -> some View {
        switch item {
        case .timed: AccessSwitch(isOn: true, kind: .timed("38m"))
        case .locked: AccessSwitch(isOn: true, kind: .locked)
        case .mixed: AccessSwitch(isOn: true, kind: .mixed)
        case .unknown: Image(systemName: "questionmark")
        case .notApplicable: Text("–")
        }
    }

    /// Which of the key's shapes the grid is showing, by the same rules as cell,
    /// watchedCount, and the Revoke column.
    private func keyItems(watched: [Row], others: [Row]) -> [KeyItem] {
        var found: Set<KeyItem> = []
        for row in watched + others {
            let isPathTool = row.client.filterKey == nil
            let isCLI = row.client.isCLI
            // The Revoke column's own dash and question mark.
            if isPathTool {
                found.insert(.notApplicable)
            } else if !model.snapshot.canReadTCC && !hasSomethingToRevoke(row) {
                found.insert(.unknown)
            }
            for pane in Pane.allCases {
                if (pane == .links && model.snapshot.links[row.client] == nil) || (pane == .internet && !filter.isOn)
                    || ((pane == .running || pane == .other || pane == .internet) && isPathTool)
                    || (pane == .other && isCLI) {
                    found.insert(.notApplicable)
                } else if pane == .other {
                    continue
                } else if !model.snapshot.canRead(pane) {
                    found.insert(.unknown)
                } else {
                    switch switchKind(row, pane) {
                    case .timed: found.insert(.timed)
                    case .locked: found.insert(.locked)
                    case .mixed: found.insert(.mixed)
                    case .plain: break
                    }
                }
            }
        }
        for pane in Pane.allCases {
            if let count = watchedCount(watched, pane), count.on > 0, count.on < count.total { found.insert(.mixed) }
        }
        return KeyItem.allCases.filter(found.contains)
    }

    private func columnTitle(symbol: String, title: String, tip: String) -> some View {
        VStack(spacing: 4) {
            // The symbols differ in height by a few points. One height for all of them
            // puts their middles on a line, and the titles' first lines on another.
            Image(systemName: symbol).frame(height: PanelLayout.columnSymbolHeight).accessibilityHidden(true)
            Text(title).font(.caption2).lineLimit(2).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(Color.panelSecondary)
        .frame(width: PanelLayout.columnWidth, alignment: .top)
        // One element, so the tip's hint lands on the title rather than on a group.
        .accessibilityElement(children: .combine)
        .tip(tip)
    }

    private func appList(watched: [Row], others: [Row], leftovers: [Row]) -> some View {
        VStack(alignment: .leading, spacing: PanelLayout.rowSpacing) {
            watchedHeader(watched)
            if watched.isEmpty {
                Text("No watched apps are installed or running.").foregroundStyle(Color.panelSecondary)
            }
            ForEach(watched) { row($0) }

            if !others.isEmpty {
                sectionTitle("Other apps with access").padding(.top, 4)
                    .tip("Apps you don't watch that have Device Control, Screen Recording, Input Monitoring, or Automation. Revoke lists them but never revokes them by itself. Right-click one to watch it or hide it.")
                ForEach(others) { row($0) }
            }

            if !leftovers.isEmpty {
                HStack {
                    sectionTitle("Deleted apps")
                    Spacer()
                    Button("Remove All") { model.removeLeftovers() }
                        .buttonStyle(PanelButtonStyle(prominent: false))
                        .disabled(model.isRevoking)
                        .accessibilityLabel("Remove all deleted apps")
                        .tip("Removes every deleted app's leftover entries from the privacy lists.")
                }
                .padding(.top, 4)
                Text("macOS kept these permissions after the apps were deleted or replaced. Nothing installed can use them.")
                    .font(.caption)
                    .foregroundStyle(Color.panelSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(leftovers) { leftoverRow($0) }
            }
        }
    }

    private func header(_ rows: [Row]) -> some View {
        let eligible = rows.filter { !$0.availableTimers.isEmpty }
        // The name and the status share a line: the status is one short sentence.
        return HStack(alignment: .firstTextBaseline, spacing: PanelLayout.rowSpacing) {
            Text("Revoke").font(.headline).accessibilityAddTraits(.isHeader)
            Text(model.statusText).font(.subheadline).foregroundStyle(Color.panelSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .tip(lockHelp)
            Spacer(minLength: PanelLayout.rowSpacing)
            if !eligible.isEmpty {
                Menu {
                    ForEach(eligible) { row in timerChoices(row) }
                } label: {
                    Label("Allow Temporarily", systemImage: "timer")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .disabled(model.isRevoking || !filter.isOn)
                .tip("Choose a blocked app and network permission, then how long to allow it. Automatic revocation settings still apply.")
            }
            Button(action: openSettings) {
                Image(systemName: "gearshape").font(.title3)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.panelSecondary)
            .tip("Settings")
            .accessibilityLabel("Settings")
        }
    }

    /// What the menu bar lock is showing, and why.
    private var lockHelp: String {
        if !model.snapshot.canReadTCC {
            return "Revoke can't read the permissions list without Full Disk Access, so the lock shows a warning."
        }
        if settings.lockFollowsRunningOnly {
            return model.lockIsOpen
                ? "The lock is open while a watched app is running."
                : "The lock is closed: no watched app is running. Access left on is listed above, and a watched app gets it back when it starts."
        }
        return model.lockIsOpen
            ? "The lock is open while a watched app is running or has Device Control, Screen Recording, or Input Monitoring."
            : "The lock is closed: no watched app is running or has Device Control, Screen Recording, or Input Monitoring."
    }

    private var fullDiskAccessNotice: some View {
        VStack(alignment: .leading, spacing: PanelLayout.rowSpacing) {
            Label("Full Disk Access is optional", systemImage: "info.circle")
                .font(.subheadline.weight(.semibold))
            Text("Network controls, link prompts, and resets work without Full Disk Access. To see the four macOS privacy columns, allow Revoke to read the permissions list and choose Quit & Reopen.")
                .font(.caption)
                .fixedSize(horizontal: false, vertical: true)
            Button("Open Full Disk Access Settings") { NSWorkspace.shared.open(Pane.fullDiskAccessURL) }
                .buttonStyle(PanelButtonStyle(prominent: false))
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.yellow.opacity(0.15), in: RoundedRectangle(cornerRadius: 8))
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.caption.weight(.semibold))
            .foregroundStyle(Color.panelSecondary)
            // As written, not in capitals, which a screen reader may spell out.
            .accessibilityLabel(title)
            .accessibilityAddTraits(.isHeader)
    }

    /// One row for every watched app at once. It's shaded, has a stack where an app
    /// has its icon, and says how many apps it covers, so it doesn't read as one more
    /// app; under a switch that's on for some apps and off for others, it says for how
    /// many.
    private func watchedHeader(_ watched: [Row]) -> some View {
        HStack(spacing: PanelLayout.columnSpacing) {
            HStack(spacing: PanelLayout.rowSpacing) {
                Image(systemName: "square.stack.3d.up.fill")
                    .foregroundStyle(Color.panelSecondary)
                    .frame(width: PanelLayout.iconSize, height: PanelLayout.iconSize)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 0) {
                    ViewThatFits(in: .horizontal) {
                        if !watched.isEmpty { Text("All watched apps").fixedSize() }
                        Text("Watched")
                    }
                    .font(.callout.weight(.semibold))
                    if !watched.isEmpty {
                        ViewThatFits(in: .horizontal) {
                            Text(watched.count == 1 ? "Switches act on the one app" : "Switches act on all \(watched.count)")
                                .fixedSize()
                            Text(watched.count == 1 ? "1 app" : "All \(watched.count) apps")
                        }
                        .font(.caption2).foregroundStyle(Color.panelSecondary)
                    }
                }
                .lineLimit(1)
            }
            .tip("Apps Revoke looks after: Revoke All Watched and the automatic options cover them. Right-click one to stop it or stop watching it, or choose in Settings.")
            .frame(maxWidth: .infinity, alignment: .leading)
            if !watched.isEmpty {
                ForEach(Pane.allCases) { pane in
                    VStack(spacing: 1) {
                        watchedCell(watched, pane)
                        Text(watchedCount(watched, pane).flatMap { $0.on > 0 && $0.on < $0.total ? "\($0.on) of \($0.total)" : nil } ?? " ")
                            .font(.caption2).foregroundStyle(Color.panelSecondary).lineLimit(1)
                            .accessibilityHidden(true)
                    }
                    .frame(width: PanelLayout.columnWidth)
                }
                VStack(spacing: 1) {
                    watchedAllAccessCell(watched)
                    Text(" ").font(.caption2).accessibilityHidden(true)
                }
                .frame(width: PanelLayout.columnWidth)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("All watched apps")
        // The shading reaches a little past the row without moving its columns.
        // What `.quaternary` at half strength came to, spelled out so the tests can count it.
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.panelPrimary.opacity(PanelPalette.shadeOpacity)).padding(.horizontal, -8))
    }

    /// How many watched apps have a column's switch on, of those it applies to, or nil
    /// for a column with no switch to count.
    private func watchedCount(_ watched: [Row], _ pane: Pane) -> (on: Int, total: Int)? {
        guard pane != .other, model.snapshot.canRead(pane), pane != .internet || filter.isOn else { return nil }
        let rows = watched.filter { row in
            if pane == .links { return model.snapshot.links[row.client] != nil }
            if pane == .running || pane == .localNetwork || pane == .internet { return row.client.filterKey != nil }
            return row.client.bundleID != nil
        }
        return rows.isEmpty ? nil : (rows.filter { $0.isAllowed(pane) }.count, rows.count)
    }

    private func row(_ row: Row) -> some View {
        HStack(spacing: PanelLayout.columnSpacing) {
            // A line each: joined, they wrapped in the middle of a phrase. Access that's
            // on for now has no line here: the list at the top says when it ends, and
            // the switch shows the time left, so a third copy only made the row taller
            // than its neighbors.
            label(row, captions: [
                AppInfo.role(row.client),
                row.deadline.map { "Revokes at \($0.formatted(date: .omitted, time: .shortened))" },
            ].compactMap { $0 }, deadlineCaption: row.deadline == nil ? nil : AppInfo.role(row.client) == nil ? 0 : 1)
            ForEach(Pane.allCases) { pane in
                cell(row, pane).frame(width: PanelLayout.columnWidth)
            }
            rowAllAccessCell(row).frame(width: PanelLayout.columnWidth)
        }
        .contentShape(Rectangle())
        // One group per app, so VoiceOver says whose switches these are on the way in
        // and can step over an app in one move.
        .accessibilityElement(children: .contain)
        .accessibilityLabel(row.name)
        // The right-click menu again, as VoiceOver actions on the app's group: a row
        // can't take keyboard focus, so there's nothing to open the menu from.
        .accessibilityActions {
            reviewAccess(row)
            if row.isRunning || model.isRunning(row.client) {
                Button("Stop App") { model.stop(row.client) }
                    .disabled(model.isRevoking)
            }
            if settings.isWatched(row.client) {
                Button("Stop Watching") { settings.setWatched(row.client, false) }
            } else {
                Button("Watch") { settings.setWatched(row.client, true) }
                Button("Hide from This List") { settings.setHidden(row.client, true) }
            }
        }
        .contextMenu {
            if !row.availableTimers.isEmpty {
                Section("Allow Temporarily") { timerChoices(row) }
                    .disabled(model.isRevoking || !filter.isOn)
            }
            reviewAccess(row)
            // For an app, or a helper it left behind, running with no window to close.
            if row.isRunning || model.isRunning(row.client) {
                Button("Stop App") { model.stop(row.client) }
                    .disabled(model.isRevoking)
                Divider()
            }
            if settings.isWatched(row.client) {
                Button("Stop Watching") { settings.setWatched(row.client, false) }
            } else {
                Button("Watch") { settings.setWatched(row.client, true) }
                Button("Hide from This List") { settings.setHidden(row.client, true) }
            }
        }
    }

    /// The person can narrow an existing grant without first resetting it.
    /// Also available when the four privacy columns are unreadable.
    @ViewBuilder
    private func reviewAccess(_ row: Row) -> some View {
        if let id = row.client.filterKey {
            Button("Permission Profile…") {
                openSettings()
                if model.profileTarget == nil { model.profileTarget = ProfileTarget(id: id) }
            }
            ForEach(Pane.allCases.filter { $0.tccService != nil }) { pane in
                Button("Review \(pane.title)…") {
                    model.openSettings(toGrant: pane, for: row.client)
                }
            }
            Button("Review Photos Privacy…") { NSWorkspace.shared.open(Pane.photosURL) }
                .help("Opens the Mac’s Photos list. Revoke can’t read that list. Screen Recording can still show photos on screen.")
            Divider()
        }
    }

    /// A deleted app gets one button rather than switches: nothing it left behind
    /// is worth keeping, and none of it can be switched back on.
    private func leftoverRow(_ row: Row) -> some View {
        let on = Pane.allCases.filter { $0 != .internet && row.isAllowed($0) }.map(\.shortTitle)
        return HStack(spacing: PanelLayout.columnSpacing) {
            label(row, captions: [on.isEmpty ? "Listed, switched off" : "\(on.formatted(.list(type: .and))) on"])
            Button("Remove") { model.removeLeftovers([row.client]) }
                .buttonStyle(PanelButtonStyle(prominent: false))
                .disabled(model.isRevoking)
                .fixedSize()
                .accessibilityLabel("Remove \(row.name)")
                .tip("Remove \(row.client.key) from the privacy lists.")
        }
    }

    /// An app's icon and name, with a short line under the name for each caption.
    /// `deadlineCaption` is which of them, if any, says when the time limit ends.
    private func label(_ row: Row, captions: [String], deadlineCaption: Int? = nil) -> some View {
        HStack(spacing: PanelLayout.rowSpacing) {
            Image(nsImage: row.icon)
                .resizable()
                .frame(width: PanelLayout.iconSize, height: PanelLayout.iconSize)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(row.name).lineLimit(1).truncationMode(.middle)
                    .tip("\(row.name) (\(row.client.key))")
                ForEach(Array(captions.enumerated()), id: \.offset) { index, caption in
                    Text(caption).font(.caption2).foregroundStyle(Color.panelSecondary)
                        .lineLimit(1)
                        .tip(index == deadlineCaption ? "The time limit in Settings switches this app's access off then."
                             : caption)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// A cell with nothing to switch. The dash alone is read as "en dash" or not at
    /// all, so VoiceOver gets the column's name and that it doesn't apply.
    private func dash(_ column: String, tip: String) -> some View {
        Text("–")
            .foregroundStyle(Color.panelSecondary)
            .accessibilityLabel("\(column) doesn't apply")
            .tip(tip)
    }

    /// A cell Revoke can't read. The symbol's own name is "Question Mark".
    private func unknown(_ column: String) -> some View {
        Image(systemName: "questionmark")
            .foregroundStyle(Color.panelSecondary)
            .accessibilityLabel("\(column) unknown")
            .tip("Revoke needs Full Disk Access to see this.")
    }

    @ViewBuilder
    private func cell(_ row: Row, _ pane: Pane) -> some View {
        if pane == .links && model.snapshot.links[row.client] == nil {
            dash(pane.title, tip: "Nothing opens \(row.name) with a link or a file.")
        } else if pane == .internet && !filter.isOn {
            dash(pane.title, tip: "Install Revoke's network filter in Settings to keep an app to its model's hosts.")
        } else if (pane == .running || pane == .other || pane == .internet) && row.client.filterKey == nil {
            dash(pane.title, tip: "Only System Settings can change command-line tools listed by path.")
        } else if pane == .other && row.client.isCLI {
            dash(pane.title, tip: "Only System Settings can change privacy permissions for command-line tools.")
        } else if pane == .other {
            otherMenu(row)
        } else if !model.snapshot.canRead(pane) {
            unknown(pane.title)
        } else {
            let kind = switchKind(row, pane)
            Toggle("\(pane.title) for \(row.name)", isOn: Binding(
                get: { row.isAllowed(pane) },
                set: { model.set(pane, on: $0, for: row.client) }))
                .toggleStyle(AccessSwitchStyle(kind: kind))
                .accessibilityValue(spokenValue(row, pane, kind))
                .disabled(model.isRevoking)
                .tip(help(row, pane))
        }
    }

    @ViewBuilder
    private func watchedCell(_ watched: [Row], _ pane: Pane) -> some View {
        if pane == .links && watched.allSatisfy({ model.snapshot.links[$0.client] == nil }) {
            dash(pane.title, tip: "No watched app registers links or files.")
        } else if pane == .internet && !filter.isOn {
            dash(pane.title, tip: "Install Revoke's network filter in Settings to keep apps to their models' hosts.")
        } else if pane == .other {
            watchedOtherMenu(watched)
        } else if !model.snapshot.canRead(pane) {
            unknown(pane.title)
        } else {
            let isOn = watched.contains { row in
                let applies = switch pane {
                case .running, .localNetwork, .internet: row.client.filterKey != nil
                default: row.client.bundleID != nil
                }
                return applies && row.isAllowed(pane)
            }
            let count = watchedCount(watched, pane)
            let isMixed = count.map { $0.on > 0 && $0.on < $0.total } ?? false
            Toggle("\(pane.title) for all watched apps", isOn: Binding(
                get: { isOn },
                set: { model.set(pane, on: $0, forWatched: watched) }))
                .toggleStyle(AccessSwitchStyle(kind: isMixed ? .mixed : .plain))
                .accessibilityValue(count.map { isMixed ? "On for \($0.on) of \($0.total) apps" : isOn ? "On" : "Off" } ?? "")
                .disabled(model.isRevoking)
                .tip(watchedHelp(watched, pane, isOn: isOn))
        }
    }

    @ViewBuilder
    private func watchedAllAccessCell(_ watched: [Row]) -> some View {
        let isOn = watched.contains(where: hasSomethingToRevoke)
        if !isOn && !model.snapshot.canReadTCC {
            unknown("Access")
        } else {
            // A button, not a switch: it only ever takes access away. With nothing
            // to take, it isn't drawn: see PanelButtonStyle.isIdle.
            Button("Revoke") { model.revokeWatched(reason: nil) }
                .buttonStyle(PanelButtonStyle(prominent: false, compact: true, isIdle: !isOn))
                .disabled(model.isRevoking || !isOn)
                .accessibilityLabel("Revoke all access for all watched apps")
                .tip(isOn
                     ? "Switches off every access switch the watched apps have, Links included, and resets Other. Running apps keep going."
                     : "Every watched app's access switches are off.")
        }
    }

    /// Revoking ends a timed internet grant even when the person chose to
    /// leave ordinary internet access alone.
    private func hasSomethingToRevoke(_ row: Row) -> Bool {
        row.hasAccess(filterIsOn: filter.isOn)
            || (settings.limitsInternetOnRevoke(row.client.key) || row.internetUntil != nil) && filter.isOn && row.client.filterKey != nil
                && !model.isMissing(row.client) && row.isAllowed(.internet)
    }

    @ViewBuilder
    private func rowAllAccessCell(_ row: Row) -> some View {
        let isOn = hasSomethingToRevoke(row)
        if row.client.filterKey == nil {
            dash("Revoke", tip: "Only System Settings can change command-line tools listed by path.")
        } else if !isOn && !model.snapshot.canReadTCC {
            unknown("Access")
        } else {
            Button("Revoke") { model.revoke([row.client], panes: Pane.access, reason: nil) }
                .buttonStyle(PanelButtonStyle(prominent: false, compact: true, isIdle: !isOn))
                .disabled(model.isRevoking || !isOn)
                .accessibilityLabel("Revoke all access for \(row.name)")
                .tip(isOn
                     ? "Switches off every access switch \(row.name) has, Links included, and resets Other. Running stays as it is."
                     : "All of \(row.name)'s access switches are off.")
        }
    }

    /// Access Revoke can't see gets a menu to reset it rather than a switch, which
    /// would have nothing true to show.
    private func otherMenu(_ row: Row) -> some View {
        let access = AppInfo.otherAccess(row.client)
        return Menu {
            ForEach(access) { item in
                Button("Reset \(item.title)") { model.reset([item], for: row.client) }
                    .help(item.explanation)
            }
            Divider()
            Button("Reset All of These") { model.reset(access, for: row.client) }
        } label: {
            // The name goes in the menu's own label: a label set on the Menu from
            // outside is dropped, and VoiceOver read the symbol's name instead.
            Label("Reset other access for \(row.name)", systemImage: "arrow.counterclockwise")
                .labelStyle(.iconOnly)
                .foregroundStyle(Color.panelSecondary)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .disabled(model.isRevoking)
        .tip("\(row.name) can ask for \(access.map(\.title).formatted(.list(type: .and))). macOS doesn't let other apps see who has these, so this is a menu rather than a switch: reset one and \(row.name) asks again the next time it needs it. Revoke All Watched resets them all.")
    }

    private func watchedOtherMenu(_ watched: [Row]) -> some View {
        let askable = Set(watched.flatMap { AppInfo.otherAccess($0.client) })
        let access = OtherAccess.allCases.filter(askable.contains)
        let clients = watched.map(\.client)
        return Menu {
            ForEach(access) { item in
                Button("Reset \(item.title)") { model.reset([item], for: clients) }
                    .help(item.explanation)
            }
            Divider()
            Button("Reset All of These") { model.reset(access, for: clients) }
        } label: {
            Label("Reset other access for all watched apps", systemImage: "arrow.counterclockwise")
                .labelStyle(.iconOnly)
                .foregroundStyle(Color.panelSecondary)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .disabled(model.isRevoking)
        .tip("Resets \(access.map(\.title).formatted(.list(type: .or))) for every watched app, so they ask again the next time they need it.")
    }

    private func watchedHelp(_ watched: [Row], _ pane: Pane, isOn: Bool) -> String {
        if pane == .running {
            return isOn
                ? "Stops every watched app, its helpers, and everything they started, such as an agent's shells and tools. The switches stay as they are."
                : "No watched apps are running. Switch an app's Running switch on to open it."
        }
        if pane == .links {
            return isOn
                ? "Switches Links off for every watched app, so Revoke asks you before links or files open them."
                : "Revoke asks you before links or files open any watched app. Switch on to let them open directly."
        }
        if pane == .internet {
            return isOn
                ? "Keeps every watched app to its own model provider's hosts on the internet, and the ones you added in Settings."
                : "Revoke is keeping every watched app to its model's hosts. Switch on to give them the whole internet using each app’s profile."
        }
        if pane == .localNetwork && filter.isOn {
            if isOn {
                return "Blocks every watched app from reaching your local network."
            }
            return watched.contains(where: \.isBlockedFromLocalNetwork)
                ? "Revoke is keeping watched apps off your local network. Switch on to lift blocks using each app’s profile."
                : "Off in System Settings. Switching it on opens it."
        }
        return isOn
            ? "Switches \(pane.title) off for every watched app."
            : "Off for every watched app. Switching it on opens System Settings."
    }

    /// What VoiceOver says a switch's value is, where "on" alone would mislead.
    private func spokenValue(_ row: Row, _ pane: Pane, _ kind: AccessSwitchStyle.Kind) -> String {
        switch kind {
        case .timed:
            guard let until = row.allowedUntil(pane) else { return "On" }
            let left = Allowances.spoken(minutes: Allowances.minutesLeft(until: until, now: model.clock))
            return "On for now, until \(until.formatted(date: .omitted, time: .shortened)), \(left) left. Choose Keep On above to remove the timer, or switch off to end access."
        case .locked: return "On. Only System Settings can change it."
        case .mixed: return "Limited access. Review the scope in System Settings."
        case .plain: return row.isAllowed(pane) ? "On" : "Off"
        }
    }

    private func help(_ row: Row, _ pane: Pane) -> String {
        if let until = row.allowedUntil(pane), until > model.clock, row.isAllowed(pane) {
            let left = Allowances.spoken(minutes: Allowances.minutesLeft(until: until, now: model.clock))
            let then = pane == .localNetwork ? "blocks local connections" : "restores the previous internet limit"
            return "\(row.name) has \(pane.title) until \(until.formatted(date: .omitted, time: .shortened)), \(left) from now. Then Revoke \(then). Change the time or choose Keep On above, or switch off to end access."
        }
        if let minutes = settings.profile(for: row.client.key).networkMinutes(pane) {
            if row.availableTimers.contains(pane) {
                return "Switch on for \(Settings.describe(minutes: minutes)). Choose Keep On afterward to remove the timer."
            }
            if pane == .localNetwork && row.isBlockedFromLocalNetwork && row.entries[pane]?.access == .denied {
                return "Switch on to review Local Network in System Settings first. Then start the timer in Revoke."
            }
        }
        if pane == .running {
            if row.isRunning {
                return "\(row.name) is running. Switch off to stop it, its helpers, and everything they started, such as an agent's shells and tools."
            }
            if !AppInfo.hasAppBundle(row.client) {
                return "\(row.name) isn't running. Start it from your terminal or T3 Code."
            }
            return "\(row.name) isn't running. Switch on to open it."
        }
        if pane == .internet {
            let hosts = model.internetHosts(for: row.client)
            let kept = hosts.isEmpty ? "off the internet altogether, until you add its model's hosts in Settings"
                : "to \(hosts.formatted(.list(type: .and))) on the internet"
            return row.isInternetLimited
                ? "Revoke is keeping \(row.name), and the commands it starts, \(kept). Switch on for the whole internet or choose Allow Temporarily for a timer."
                : "\(row.name) can reach anywhere on the internet. Switch off to keep it, and the commands it starts, \(kept). Your local network has its own switch."
        }
        if pane == .links, let links = model.snapshot.links[row.client] {
            let open = Self.ways(links.open)
            let confirm = links.open.contains(where: \.isFile)
                ? " macOS asks you to confirm each file type." : ""
            if links.guarded.isEmpty {
                return "Web pages, documents, and other apps can open \(row.name) with \(open), which can carry instructions for it. Switch off to have Revoke ask you first, every time.\(confirm)"
            }
            let guarded = Self.ways(links.guarded)
            if links.open.isEmpty {
                return "Revoke asks you before \(guarded) open \(row.name), and shows what they carry. Switch on to let them open it directly."
            }
            return "Revoke asks you before \(guarded) open \(row.name), but \(open) still open it directly. Switch off to have Revoke ask about those too.\(confirm)"
        }
        if pane == .localNetwork && filter.isOn {
            if row.isBlockedFromLocalNetwork {
                if row.entries[pane]?.access == .denied {
                    return "Both Revoke and macOS block \(row.name). Switch on to lift Revoke’s block and open System Settings."
                }
                return "Revoke is keeping \(row.name) off your local network. Switch on to lift the block or choose Allow Temporarily for a timer."
            }
            return row.isAllowed(pane)
                ? "\(row.name) can reach your local network. Switch off to block it."
                : "Off in System Settings. Switching it on opens it."
        }
        guard row.isAllowed(pane) else {
            if let guidance = pane.scopedGuidance {
                return "Review access in System Settings. " + guidance
            }
            return "Off. Switching it on opens System Settings."
        }
        if row.entries[pane]?.isLimited == true, row.client.bundleID != nil {
            return "\(row.name) has limited access. Review the scope in System Settings. Switch off to reset the whole column for this app."
        }
        if pane.tccutilServices.isEmpty || row.client.bundleID == nil {
            return "\(row.name) has \(pane.title). Only System Settings can change this, so switching it off opens it."
        }
        return "\(row.name) has \(pane.title). Switch off to revoke."
    }

    /// "claude:// links and .skill files".
    private static func ways(_ links: [Link]) -> String {
        let schemes = links.filter { !$0.isFile }.map(\.description)
        let files = Array(Set(links.filter(\.isFile).map(\.description))).sorted()
        var parts: [String] = []
        if !schemes.isEmpty { parts.append("\(schemes.formatted(.list(type: .and))) links") }
        if !files.isEmpty { parts.append("\(files.formatted(.list(type: .and))) files") }
        return parts.joined(separator: " and ")
    }
}

/// A switch that is orange while access is on, whether or not the panel has focus.
/// System switches turn gray in a window that isn't key, which made on and off hard
/// to tell apart at a glance.
struct AccessSwitchStyle: ToggleStyle {
    /// What a switch shows beyond on and off. None of these is told apart by color alone.
    enum Kind: Equatable {
        case plain
        /// On for some of the apps a switch covers: the knob sits in the middle.
        case mixed
        /// On, and only System Settings can change it: a lock on the knob.
        case locked
        /// On for now: a clock and the time left, in place of the knob.
        case timed(String)
    }

    var kind: Kind = .plain

    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            AccessSwitch(isOn: configuration.isOn, kind: kind)
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }
        }
    }
}

/// How a switch is drawn, shared by the switches and the key that explains them.
struct AccessSwitch: View {
    let isOn: Bool
    let kind: AccessSwitchStyle.Kind

    var body: some View {
        if case .timed(let left) = kind, isOn {
            HStack(spacing: 2) {
                Image(systemName: "clock").font(.system(size: 9, weight: .semibold))
                Text(left).font(.system(size: 10, weight: .semibold)).monospacedDigit()
            }
            .foregroundStyle(Color.panelPrimary)
            .frame(width: 46, height: 18)
            .background(Color.orange.opacity(0.22), in: Capsule())
            .overlay(Capsule().strokeBorder(.orange, lineWidth: 1.5))
            // The keyboard's focus ring follows the capsule too, not its bounding box.
            .contentShape([.interaction, .focusEffect], Capsule())
        } else {
            Capsule()
                .fill(isOn ? Color.orange : Color.panelTrack)
                .frame(width: 30, height: 18)
                .overlay(alignment: kind == .mixed && isOn ? .center : isOn ? .trailing : .leading) {
                    Circle()
                        .fill(.white)
                        .shadow(color: .black.opacity(0.25), radius: 0.5, y: 0.5)
                        .overlay {
                            if kind == .mixed && isOn {
                                Image(systemName: "minus").font(.system(size: 8, weight: .heavy))
                                    .foregroundStyle(.black.opacity(0.75))
                            } else if kind == .locked && isOn {
                                Image(systemName: "lock.fill").font(.system(size: 7))
                                    .foregroundStyle(.black.opacity(0.75))
                            }
                        }
                        .padding(2)
                }
                .contentShape([.interaction, .focusEffect], Capsule())
        }
    }
}

/// Capsule buttons drawn to match AccessSwitchStyle, so the panel looks the same
/// whether or not it has focus.
struct PanelButtonStyle: ButtonStyle {
    let prominent: Bool
    /// Small enough to sit in a column of the grid.
    var compact = false
    /// Nothing for the button to act on. It isn't drawn, so a column of them is
    /// empty except where there's something to do, rather than a stack of dimmed
    /// buttons. It keeps its place, its tooltip, and its VoiceOver element.
    var isIdle = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(prominent ? .body.weight(.medium) : compact ? .caption : .callout)
            .foregroundStyle(isIdle ? Color.clear : prominent ? Color.white : Color.panelPrimary)
            .padding(.horizontal, prominent ? 14 : compact ? 7 : 10)
            .padding(.vertical, prominent ? 6 : compact ? 3 : 4)
            .background(isIdle ? Color.clear : prominent ? Color.panelProminent : Color.panelButton.opacity(PanelPalette.buttonOpacity), in: Capsule())
            .opacity(configuration.isPressed ? 0.7 : isEnabled ? 1 : 0.4)
            .contentShape([.interaction, .focusEffect], Capsule())
    }
}

/// The panel's own colors, as PanelPalette works them out: the system's label colors
/// are partly see-through, which on glass of unknown lightness came out under 4.5:1.
extension Color {
    private static func panel(_ pair: PanelPalette.Pair<PanelPalette.RGB>) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let rgb = pair.value(isDark: appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua)
            return NSColor(srgbRed: rgb.red, green: rgb.green, blue: rgb.blue, alpha: 1)
        })
    }

    private static func panel(_ pair: PanelPalette.Pair<Double>) -> Color {
        panel(PanelPalette.Pair(light: .gray(pair.light), dark: .gray(pair.dark)))
    }

    /// Names, titles, and button labels.
    static let panelPrimary = panel(PanelPalette.primary)
    /// Captions, column titles, and notes.
    static let panelSecondary = panel(PanelPalette.secondary)
    /// A switch that's off.
    static let panelTrack = panel(PanelPalette.track)
    /// The plain buttons' fill.
    static let panelButton = panel(PanelPalette.button)
    /// The one filled button.
    static let panelProminent = Color(
        .sRGB, red: PanelPalette.prominent.red, green: PanelPalette.prominent.green, blue: PanelPalette.prominent.blue)
    /// Something failed.
    static let panelError = panel(PanelPalette.error)
}

# Changelog

All notable changes are listed here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow
[Semantic Versioning](https://semver.org/). Each release's notes on GitHub come
from its section below.

## [1.10.0] - 2026-12-29

### Added

- Revoke looks for the coding-agent CLIs it knows every few seconds, not only while
  the panel is open, so the menu bar lock opens and a time limit starts counting when
  one starts with no app behind it.
- Grok Bot Computer Use (`co.anysphere.grok-bot-computer-use`), the helper Grok Bot
  controls the Mac through, is watched by default and revoked with Grok Bot. Its
  bundle ID isn't under Grok Bot's, so it used to be listed among the apps you don't
  watch.
- A copy of a CLI that T3 Code installed from the ACP Registry, under
  `~/.t3/tools/`, counts as that CLI as well as T3 Code: Claude Code, Codex, Cursor,
  Grok, GitHub Copilot, Kiro, OpenCode, Pi, Muse Code, Devin, Gemini, and Factory
  Droid. Blocking Gemini CLI now blocks the copy T3 Code runs too.
- The registry's other 31 agents are watched as CLIs of their own: Amp, Auggie,
  Autohand Code, Bob, Cline, CodeBuddy Code, Cortex Code, Corust Agent, crow-cli,
  DeepAgents, DimCode, Dirac, fast-agent, GitLab Duo, GLM Agent, goose, Harn, Junie,
  Kilo, Kimchi, Kimi Code, MiniMax Code, Minion Code, Mistral Vibe, Nova, Poolside,
  Qoder CLI, Qwen Code, siGit Code, Stakpak, and VT Code. Each is recognized by its
  developer's signature where its release has one, and otherwise by where it's
  installed or by a name no other tool uses.
- Revoke on quit applies to CLIs and background services, which have no quit for macOS
  to report: when the last one from a developer stops running and none of that
  developer's apps is open.
- Limiting T3 Code's internet keeps the agents it runs working. T3 Code has no model
  of its own, so its built-in hosts are its own (`t3.codes`, `t3coderelay.com`) and
  every built-in provider's. Limit an agent's own row too to keep it to one provider.
- The Kiro CLI app (`com.amazon.codewhisperer`), which starts at login, and Devin
  Computer Use (`ai.cognition.computer-use`), the helper inside Devin Desktop and the
  Devin CLI, are watched by default.
- An editor's remote tunnel set up as a service (`code tunnel service install`), which
  `launchd` runs with the editor closed, counts as the editor for the network filter
  and the menu bar lock: VS Code, VS Code Insiders, VSCodium, Cursor, and Void.
- `Scripts/coverage-check.sh` checks Revoke's lists against the Mac it runs on: registry
  agents with no row, helper apps with a bundle ID outside their app's, and programs
  that can run as `launchd` jobs without being tied to their app.

### Fixed

- A Devin CLI or Grok CLI installed with its developer's own installer wasn't
  recognized: Devin's lives in `~/.local/share/devin` and Grok's in `~/.grok/bin`,
  neither of which Revoke looked in. Factory's `droid` from Homebrew or npm, GitHub
  Copilot's and Grok's npm packages, and Kiro CLI run from its app weren't either.
  These are now recognized by their developers' signatures as well.
- Void wasn't watched: its bundle ID is `com.void`, not `com.voideditor.Void`.
- Stopping T3 Code left its background service running: `launchd` keeps that service
  alive, and started it again a few seconds after Revoke stopped it. Stop App and Stop
  All Apps now take such a job out of `launchd` as well. It comes back when you next
  log in or when the app sets it up again.
- The menu bar lock and the panel's status didn't count T3 Code's background service,
  or Claude Code started as `claude` in a terminal, as running, because those share a
  row with an app and no app was open.
- A shell command that only mentioned a CLI's folder, such as
  `sh -c "cat ~/.codex/config.toml"`, counted as that CLI running, and was blocked
  with it.
- Recognizing CLIs took about half a millisecond for each process looked at. On a Mac
  running 1,000 processes that was around 0.4 seconds of work every two seconds while
  the panel was open, and it was repeated for each process behind a connection the
  network filter checked. It now takes about five millionths of a second, and a
  process Revoke has already looked at isn't read again until it changes program.

## [1.9.0] - 2026-12-28

### Added

- T3 Code (`com.t3tools.t3code` and `com.t3tools.t3code.dev`), OpenCode Desktop
  (`ai.opencode.desktop`), and Cursor's Anysphere bundle ID (`co.anysphere.cursor`)
  are watched by default, including helpers and `t3code://` and `t3code-dev://` links.
- Full standalone CLI watching, Running / Stop App, profiles, timers, access requests,
  and network filtering for T3 Code and its provider CLIs: `t3`, `claude`, `codex`,
  `agy`, `cursor-agent`, `grok`, `copilot`, `kiro-cli`, `opencode`, `pi`, `muse`,
  `fx`, `devin`, `gemini`, and `droid`, plus T3 Code's managed tools under
  `~/.t3/tools/` (including ACP Registry agents and `cloudflared`).

## [1.8.1] - 2026-12-24

### Fixed

- Switching Links off could say "macOS kept another app" for a file type it had in
  fact taken, when macOS confirmed the change late. Revoke then didn't know which app
  the file type belonged to, so it couldn't open those files or give them back. It now
  waits for macOS, saves the app first, and repairs links left that way when it starts.

## [1.8.0] - 2026-12-24

### Added

- Set separate Local Network and Internet timers, automatic revocation rules,
  and Internet restrictions for each app in Permission Profile. Timed requests
  use the shortest applicable duration. The panel also shows the first
  automatic deadline for apps with no dated privacy grants.
- Start a Local Network or Internet timer from Allow Temporarily in the panel
  without waiting for an app to ask. Change Time lets you shorten or extend a
  running timer without interrupting access.
- Choose Keep On in a network request or beside a running timer to keep that
  access on without disconnecting. Automatic revocation settings still apply.
- Skydive has its own row when registered with macOS. Right-click an app to
  review access, including when Revoke lacks Full Disk Access.
- On macOS 27.3, the helper explains how to choose individual apps and folders.
  Device Control resets include per-app control, and Files & Folders resets
  include private folders. Earlier versions keep their existing controls.
- Reset Photos, Contacts, Calendars, and Reminders separately under Other.

### Fixed

- Settings rechecks pending network extension approval when you return from
  System Settings, even if Revoke relaunched during setup.
- Settings lists open apps, other than Apple's, even before they request a
  privacy permission.
- The profile editor scrolls on small displays with Save and Cancel in reach.
- Watched apps with network restrictions or timers stay in the panel after
  quitting so Revoke All Watched can still reach them.
- Network requests wait for the filter’s response before returning yes.
- The Revoke button stays available when a temporary Internet grant is all
  that remains to take back.

## [1.7.1] - 2026-11-24

### Fixed

- An app with Local Network on, but no entry of its own in macOS's Local Network list,
  had no Revoke button in its row, and neither did the Watched row when that was all
  the watched apps had. The switch showed it as on; the button now agrees.

## [1.7.0] - 2026-11-24

### Added

- Revoking can limit the internet too. With "Limit the internet when access is
  revoked" on in Settings, Revoke, Revoke All Watched, and the automatic options also
  switch Internet off for the apps they cover, keeping each to its developer's hosts.
  It's off unless you choose it.
- Access you gave for a while, by saying yes when an app asked, no longer looks like a
  switch left on. Its switch shows a clock and the time left, the app's row says when
  it ends, and a strip at the top of the panel lists everything that's on for now with
  an End Now button. Switching it off ends it too.
- The panel's columns are grouped by how they behave: what only macOS can grant, what
  Revoke keeps itself and switches both ways, and what only takes access away. A key
  under the panel says what each shape of switch means.
- The Watched row says how many apps it covers, and a switch that's on for only some
  of them sits in the middle and says for how many.
- Giving access back takes three steps you don't have to hunt for. Revoking takes an
  app off a privacy list altogether, so switching it on again meant the + button and
  finding the app in a file browser. Revoke now puts a small window by System Settings
  with the steps and the app's location to copy: click +, press ⇧⌘G, paste, and open.
  It works from the keyboard, and it doesn't rely on dropping an app on the list,
  which macOS 27.3 stops accepting. A request you say yes to gets one too.

### Fixed

- VoiceOver read the menu bar item as its status alone and never said "Revoke". It now
  says Revoke, then the status.
- VoiceOver stopped on each app's icon in the panel and in Settings and said only
  "image". The icons are skipped, since the name beside each says the same.
- In the panel, each app's switches are a group named for the app, so VoiceOver says
  whose they are and can step over an app in one move.
- The Settings window was titled "Revoke", like the app. It's "Revoke Settings".

### Changed

- All Access is a Revoke button in each row, since it could only ever switch off.
- Revoking an app's access also ends the whole internet it was given for a while, so
  Revoke All Watched, sleep or lock, quitting, and the time limit leave nothing on for
  now. An app whose Internet isn't limited is still left alone.
- A switch that's on and that only System Settings can change has a lock on it.
- The panel's glass has a veil of the window's background color over it. Bare, it
  took its lightness from the desktop behind it, and in the light appearance over a
  dark desktop it went mid-gray with the app names gray on gray. Reduce Transparency
  and Increase Contrast make the panel solid.
- Small gray text in the panel was about 4:1 even on white, and the white on the blue
  button the same. The panel's text now has its own solid colors, worked out to hold
  at least 4.5:1 on the veiled glass whatever is behind it, in light and dark. That
  is arithmetic, checked by the tests, and hasn't been measured on a screen yet.
- On a screen too short for it, the panel scrolls. macOS used to push its top, with
  the title and Settings, off the screen.
- The sentence about System Settings under the panel is gone: the column groups say it.

## [1.6.3] - 2026-11-11

### Added

- The escape test now also covers subnets the Mac is on outside the private ranges
  (carrier-grade NAT and global IPv6), every service Revoke resets with `tccutil`, the
  question Revoke asks before a link opens an app, `--restore-links`, and the time limit.
- Cursor may reach `cursorapi.com` and `cursor-cdn.com` while its internet is limited.
  Its own bundle names both.

### Fixed

- Blocking an app's Local Network could take its internet with it. macOS looks names
  up for every app and marks each lookup as the app's, so the filter dropped a blocked
  app's lookups whenever the DNS server was on the local network, as a home router is.
  Names macOS still remembered kept working, which hid it. An app with its Internet
  limited lost its lookups the same way when the DNS server was out on the internet.
  The filter now lets the system resolver's lookups through.
- After a timed allowance ended, the panel could still show Local Network or Internet
  as on if Revoke had been started again in between, though the filter was blocking.
  The panel now asks the filter each time it opens.
- The question `--restore-links` asks was drawn but never offered to accessibility, so
  VoiceOver found no window to read. It's a window like any other now.
- When the network filter needs allowing, the button in Settings opens the Network
  Extensions list, where Revoke's switch is. It opened Login Items & Extensions and left
  the list to find.

## [1.6.2] - 2026-11-11

### Added

- `Scripts/escape-test.sh` tries to get around a build before it's released, in the
  macOS 27 VM: it updates from the last release and checks the filter still answers,
  then blocks a test app and tries the local network and the internet every way it can.

### Fixed

- The Local Network switch couldn't block an app macOS has no Local Network entry for,
  such as one that never asked: it showed off, and switching it meant allow. With the
  filter on it now shows on, and switching it off blocks the app.

## [1.6.1] - 2026-11-11

### Fixed

- After an update, the new network filter could come up unable to hear Revoke, so
  switches for Local Network and Internet failed until the Mac restarted. The filter it
  replaced still held the name of the service they shared, and macOS never gave it to
  the new one. Each build's filter now has a service name of its own. The repair in
  1.6.0, which started the filter again, didn't fix this and is gone.
- A request for network access could be ignored as "not limited" just after an earlier
  allowance ran out, because Revoke's copy of the filter's lists was out of date. It
  reads them again before deciding.

## [1.6.0] - 2026-11-11

### Added

- Apps can ask for access with `Revoke --request` or a `revoke://request` link. Revoke shows who's asking, for
  what, and why, and nothing changes unless you say yes. Local Network is allowed for
  the time asked and then blocked again by the filter itself; for the privacy lists, yes
  opens System Settings.
- An **Internet** column. Switched off, it keeps the app and the commands it starts to
  its developer's own hosts on the internet, plus any you add in Settings. The local network keeps its own switch. A limited app can ask for
  the whole internet for a while with `revoke://request?access=internet`.

### Changed

- The time limit also resets Other access and blocks Local Network for watched apps
  that have been running that long, since Revoke can't see when those were granted.
- Device Control also covers posting synthetic clicks and keys (PostEvent), and Other
  also resets other apps' data, system administration files, developer tools,
  Bluetooth, speech recognition, and remote desktop.
- `Revoke --restore-links` asks before giving the links back.

### Fixed

- A blocked app could lift its own Local Network block by editing Revoke's settings
  while Revoke was quit. The filter's own list, saved as root, is now the one that counts.
- The link prompt shows the whole link. It used to cut it at 1,500 characters and open
  the rest unseen. Invisible characters, such as Unicode tag characters, show as escapes.
- A long link in the prompt starts at its first line, with a scroller that stays in
  view. It used to open partway down, hiding the start.
- The filter also covers devices on your network with addresses outside the private
  ranges, such as global IPv6 addresses, and helpers a blocked app starts and leaves
  behind.
- The panel says so when the filter didn't take a change, and follows the filter being
  switched off in System Settings.
- After an update, the new filter could start unable to hear Revoke, because the one
  it replaced still held their shared service name. It kept blocking, but its list
  couldn't be read or changed until the Mac restarted. Revoke now starts the filter
  again when that happens.
- One failed reset no longer stops the rest of an app's access from being revoked, and a
  time limit that can't revoke something waits before trying again.
## [1.5.2] - 2026-10-24

### Added

- **Menu bar lock opens** in Settings: while a watched app is running or has access, as
  before, or only while one is running. With the second, quitting the agents or choosing
  Stop All Apps closes the lock even if one still has Device Control, Screen Recording,
  or Input Monitoring; the panel still lists that access.

## [1.5.1] - 2026-10-23

### Fixed

- Revoke no longer lists itself in Settings or among other apps with access. It
  showed up once it had Full Disk Access, with a switch to watch itself.

## [1.5.0] - 2026-10-23

### Added

- Switches in the **Watched** header row to toggle each column across every watched app,
  and an **All Access** column on each row to switch off all of one app's access (Device
  Control through Links, plus resetting Other) while leaving Running as it is.

### Fixed

- The panel fits screens narrower than itself, such as a small display mode or a
  virtual machine's 800-point display. It used to stay 800 points wide, and macOS cut
  off its right edge, Settings button included. Now it narrows to the screen and app
  names shorten first.
- Revoke takes back links that an app registered again while Revoke wasn't running.
  It used to take them back only when they changed hands while it ran, so after Claude
  or ChatGPT started with Revoke quit, their links opened the app without asking until
  something else changed.

## [1.4.0] - 2026-10-17

### Added

- DeepSeek Harness (`com.deepseek.dsh`, and older builds as `com.deepseek.harness`),
  Antigravity IDE, Trae CN, Zed Preview, CodeBuddy, and Factory are watched by
  default, with their link schemes (`dsh://` for DeepSeek). Helpers of a watched app
  are watched with it, so quitting Cursor also covers Cursor Helper.

### Fixed

- Switching Links off for an editor no longer offers to take the source files it
  opens (`.py`, `.js`, `.md`, and the rest). Those are how the editor opens code.
  Link schemes such as `cursor://` and `antigravity://` are still covered, as are
  agent files such as `.skill` and `.mcpb`.

## [1.3.1] - 2026-10-10

### Changed

- Cursor, Grok Bot (and the rest of Anysphere's apps), VS Code, VS Code Insiders,
  VSCodium, Windsurf (now Devin Desktop), Zed, Kiro, Trae, Google Antigravity, Void, the
  GitHub Copilot app, and Conductor are watched by default, like Claude and ChatGPT.
  Agent extensions in an editor (Claude Code, Codex, Copilot) run with the editor's own
  permissions, so watching the editor covers them.

## [1.3.0] - 2026-10-09

### Added

- A **Running** column. Switching it off stops the app, its helpers, and everything they
  started, as Stop App does; switching it on opens the app. It replaces the dot under
  running apps' icons.
- **Input Monitoring** and **Full Disk Access** columns, revoked with `tccutil` like
  Device Control.
- An **Other** column: a menu that resets access macOS 27 doesn't let Revoke see, listing
  what each app can ask for. That's Automation (controlling other apps with Apple
  events, as AppleScript does: Terminal, Finder, System Events, UTM), the camera, the
  microphone, Files & Folders, App Management, and Contacts, Calendars, Reminders &
  Photos.
- Revoke's network filter now also stops devices on your network connecting to an app
  whose Local Network is switched off.
- A "What macOS doesn't let Revoke do" section in Settings.

### Changed

- Revoke All Watched and the automatic options cover the new columns, and reset
  everything under Other. They leave apps running; Stop All Apps stops them.
- The menu bar lock, and the list of other apps with access, count Input Monitoring as
  well as Device Control and Screen Recording.

### Fixed

- After you turn down a link from a command, the panel says "Kept a command (curl) in
  Terminal from opening Claude", not "Kept A command".

## [1.2.0] - 2026-10-09

### Added

- A **Links** column. Web pages, emails, documents and other apps can open an agent
  with a link (`claude://`, `codex://`, `claude-cli://`) or a file (`.skill`, `.mcpb`,
  `.dxt`), carrying instructions for it, even while it's quit. Switched off, macOS
  opens Revoke in the app's place, which shows the whole link and what's opening it,
  and opens the app only if you say so. It needs no admin, keeps working while Revoke
  isn't running, and takes links back within two seconds when an app registers them
  again. macOS asks you to confirm each file type. Revoke All Watched and the automatic
  revokes switch it off too (link schemes only, for the automatic ones).
- **Give All Links Back** in Settings, and `Revoke --restore-links`, for before you
  remove Revoke.
- **Stop App** when you right-click an app in the panel: it stops the app, its
  helpers, and everything they started, such as an agent's shells and tools.
- **Stop All Apps**, beside Revoke All Watched and in a new menu you get by
  right-clicking the menu bar icon: it stops every watched app that way, and leaves
  the switches as they are.
- Right-click an app under Other apps with access to watch it or hide it from that
  list; hidden apps are listed in Settings, where you can show them again. Right-click
  a watched app to stop watching it.
- A line under Codex Computer Use ("ChatGPT's computer use agent").

## [1.1.5] - 2026-10-09

### Added

- A line under Claude Code ("Runs Claude's Code tab") and ChatGPT ("Includes
  Codex") in the panel and Settings, saying what each app is.

## [1.1.4] - 2026-10-09

### Fixed

- Tooltips in the panel no longer change how its glass background looks. They
  sit just below what they describe, so they don't cover it.

## [1.1.3] - 2026-10-09

### Fixed

- Tooltips no longer blur the panel's switches around them.
- The status counts helpers as the app they belong to, so it says "Claude is
  running" rather than "Claude and Claude Helper are running".

## [1.1.2] - 2026-10-09

### Added

- Tooltips on everything in the panel and Settings, saying what each permission
  lets an app do, what each button and option does, and why the lock is open or
  closed.

### Fixed

- The running dots and the menu bar lock follow apps as they launch and quit,
  even while the panel is open.
- Clicking outside the panel closes it.

## [1.1.1] - 2026-10-09

### Fixed

- Revoke no longer crashes when the network filter can't be reached, for example
  while the filter restarts after an update.

## [1.1.0] - 2026-10-09

### Changed

- The menu bar lock now opens while any watched app is running, not only while
  one has access, and closes when none is. The status text says which are running.
- The panel shows a dot under the icon of each app that is running.

## [1.0.0] - 2026-10-04

### Added

- A menu bar panel with a switch per app for Device Control and Data Access,
  Screen & System Audio Recording, and Local Network. The menu bar lock opens
  while a watched app has Device Control or Screen Recording.
- Switching Device Control or Screen & Audio off revokes it with Apple's
  `tccutil`, and the app asks again the next time it needs access. Switching it
  on opens the right pane of System Settings, because only you can grant access.
- A network filter, installed from Settings, that keeps an app off your local
  network while you have its Local Network switched off. Commands the app starts
  are blocked too, and the internet stays reachable.
- Revoke All Watched, and automatic revoking when a watched app quits, after a
  time limit, or when the Mac sleeps or the screen locks.
- A Deleted apps section that clears the permissions macOS keeps after an app is
  deleted or replaced.
- Apps from Anthropic and OpenAI are watched by default.

[1.10.0]: https://github.com/benjweaver/revoke/releases/tag/v1.10.0
[1.9.0]: https://github.com/benjweaver/revoke/releases/tag/v1.9.0
[1.8.1]: https://github.com/benjweaver/revoke/releases/tag/v1.8.1
[1.8.0]: https://github.com/benjweaver/revoke/releases/tag/v1.8.0
[1.7.1]: https://github.com/benjweaver/revoke/releases/tag/v1.7.1
[1.7.0]: https://github.com/benjweaver/revoke/releases/tag/v1.7.0
[1.6.3]: https://github.com/benjweaver/revoke/releases/tag/v1.6.3
[1.6.2]: https://github.com/benjweaver/revoke/releases/tag/v1.6.2
[1.6.1]: https://github.com/benjweaver/revoke/releases/tag/v1.6.1
[1.6.0]: https://github.com/benjweaver/revoke/releases/tag/v1.6.0
[1.5.2]: https://github.com/benjweaver/revoke/releases/tag/v1.5.2
[1.5.1]: https://github.com/benjweaver/revoke/releases/tag/v1.5.1
[1.5.0]: https://github.com/benjweaver/revoke/releases/tag/v1.5.0
[1.4.0]: https://github.com/benjweaver/revoke/releases/tag/v1.4.0
[1.3.1]: https://github.com/benjweaver/revoke/releases/tag/v1.3.1
[1.3.0]: https://github.com/benjweaver/revoke/releases/tag/v1.3.0
[1.2.0]: https://github.com/benjweaver/revoke/releases/tag/v1.2.0
[1.1.5]: https://github.com/benjweaver/revoke/releases/tag/v1.1.5
[1.1.4]: https://github.com/benjweaver/revoke/releases/tag/v1.1.4
[1.1.3]: https://github.com/benjweaver/revoke/releases/tag/v1.1.3
[1.1.2]: https://github.com/benjweaver/revoke/releases/tag/v1.1.2
[1.1.1]: https://github.com/benjweaver/revoke/releases/tag/v1.1.1
[1.1.0]: https://github.com/benjweaver/revoke/releases/tag/v1.1.0
[1.0.0]: https://github.com/benjweaver/revoke/releases/tag/v1.0.0

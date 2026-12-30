// Checks Revoke's own lists against what's on this Mac. Built with the app's real
// sources (Shared/AgentCLI.swift, App/Pane.swift) by Scripts/coverage-check.sh, so it
// reports what Revoke would do, not what a copy of its rules would.
//
// It reads; it never runs, installs, or changes anything it looks at.
import AppKit

var gaps = 0
func gap(_ text: String) { gaps += 1; print("  GAP   \(text)") }
func ok(_ text: String) { print("  ok    \(text)") }
func note(_ text: String) { print("        \(text)") }

func run(_ path: String, _ arguments: [String]) -> String {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: path)
    process.arguments = arguments
    let output = Pipe()
    process.standardOutput = output
    process.standardError = output
    guard (try? process.run()) != nil else { return "" }
    let data = output.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return String(decoding: data, as: UTF8.self)
}

/// A program's signing identifier and team, as `codesign` reads them from the file.
func signature(of path: String) -> (identifier: String?, team: String?) {
    var identifier: String?, team: String?
    for line in run("/usr/bin/codesign", ["-dv", path]).split(separator: "\n") {
        if line.hasPrefix("Identifier=") { identifier = String(line.dropFirst("Identifier=".count)) }
        if line.hasPrefix("TeamIdentifier=") { team = String(line.dropFirst("TeamIdentifier=".count)) }
    }
    return (identifier, team == "not set" ? nil : team)
}

func bundleID(of bundle: String) -> String? {
    (NSDictionary(contentsOfFile: bundle + "/Contents/Info.plist") as? [String: Any])?["CFBundleIdentifier"] as? String
}

func isWatched(_ id: String) -> Bool {
    Client.bundle(id).vendor.map(Client.watchedVendors.contains) == true
}

func isMachO(_ path: String) -> Bool {
    guard let handle = FileHandle(forReadingAtPath: path) else { return false }
    defer { try? handle.close() }
    let magic = [UInt8](handle.readData(ofLength: 4))
    return [[0xcf, 0xfa, 0xed, 0xfe], [0xca, 0xfe, 0xba, 0xbe], [0xca, 0xfe, 0xba, 0xbf]].contains(magic)
}

// MARK: - T3 Code's ACP Registry

/// Every agent in the registry T3 Code last fetched should be a CLI Revoke lists, so
/// the copy T3 Code installs under ~/.t3/tools/<id>/ counts as that CLI too.
func checkRegistry(_ path: String) {
    print("ACP Registry (\(path))")
    guard let data = FileManager.default.contents(atPath: path),
          let registry = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let agents = registry["agents"] as? [[String: Any]] else {
        note("not found or unreadable: open T3 Code once so it fetches the registry")
        return
    }
    var missing = 0
    for agent in agents {
        guard let id = agent["id"] as? String else { continue }
        let matched = AgentCLI.matchIDs(signingID: nil, teamID: nil, path: "/Users/someone/.t3/tools/\(id)/1.0.0/agent")
        if matched.subtracting(["com.t3tools.t3code"]).isEmpty {
            missing += 1
            gap("\(id) (\(agent["name"] as? String ?? "?")) has no row: add it to AgentCLI.registryAgents")
        }
    }
    if missing == 0 { ok("all \(agents.count) agents are CLIs Revoke lists") }
}

// MARK: - Apps

/// Programs every Electron app carries, which register nothing an agent could use.
let ordinaryHelpers: Set<String> = ["ShipIt", "chrome_crashpad_handler", "crashpad_handler"]
/// Bundle IDs many apps share for their Electron and updater helpers. They're counted
/// with the app they're inside, by where they are.
func isSharedHelper(_ id: String) -> Bool {
    id.hasPrefix("com.github.Electron") || id.hasPrefix("org.sparkle-project.") || id.hasPrefix("com.github.Squirrel")
}

func checkApp(_ app: String) {
    guard let id = bundleID(of: app) else { return }
    let name = (app as NSString).lastPathComponent
    print("\(name) (\(id))")
    guard isWatched(id) else {
        gap("\(id) isn't watched by default: add it to Client.watchedApps")
        return
    }
    let vendor = Client.bundle(id).vendor
    var problems = 0
    let contents = app + "/Contents"
    guard let walker = FileManager.default.enumerator(atPath: contents) else { return }
    while let relative = walker.nextObject() as? String {
        let path = contents + "/" + relative
        let file = (relative as NSString).lastPathComponent
        // A helper app with a bundle ID outside the app's is its own entry in the
        // privacy lists, and isn't watched unless Revoke says whose it is.
        if [".app", ".xpc", ".appex"].contains(where: file.hasSuffix) {
            if let nested = bundleID(of: path), !isSharedHelper(nested), Client.bundle(nested).vendor != vendor {
                problems += 1
                gap("\(nested) (\(relative)) isn't counted with \(name): add it to Client.helperVendors")
            }
            continue
        }
        // launchd jobs the app carries.
        if relative.hasPrefix("Library/Launch"), file.hasSuffix(".plist"),
           let job = NSDictionary(contentsOfFile: path) as? [String: Any] {
            let program = (job["Program"] as? String) ?? (job["BundleProgram"] as? String)
                ?? (job["ProgramArguments"] as? [String])?.first ?? "?"
            note("carries a launchd job: \(job["Label"] as? String ?? file) runs \(program)")
            continue
        }
        // A program that can set itself up as a launchd job runs with the app closed,
        // and launchd starts it, so only its signature ties it to the app.
        guard !relative.contains(".app/"), !relative.contains(".xpc/"), !file.contains("."),
              FileManager.default.isExecutableFile(atPath: path), isMachO(path),
              !ordinaryHelpers.contains(file) else { continue }
        // The sign of one: it carries a job's property list to fill in, and calls launchctl.
        // A path under LaunchAgents alone isn't: agents' own rules mention those.
        let strings = run("/bin/sh", ["-c", "LC_ALL=C /usr/bin/strings -n 8 \"$1\" | LC_ALL=C /usr/bin/grep -o -E '<key>Label</key>|launchctl' | /usr/bin/sort -u | /usr/bin/wc -l", "_", path])
        guard (Int(strings.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0) == 2 else { continue }
        let signed = signature(of: path)
        // Inside the app's own signature it's already the app; otherwise Revoke has to know it.
        let matched = AgentCLI.matchIDs(signingID: signed.identifier, teamID: signed.team, path: path)
        if signed.identifier == id || signed.identifier?.hasPrefix(id + ".") == true || !matched.isEmpty {
            note("\(relative) can run as a launchd job, and counts as \(matched.sorted().first ?? id)")
        } else {
            problems += 1
            gap("\(relative) (signed \(signed.identifier ?? "?"), team \(signed.team ?? "none")) can run as a launchd job that nothing ties to \(name): add it to AgentCLI.appServices")
        }
    }
    if problems == 0 { ok("helpers and background programs are accounted for") }
}

// MARK: - launchd jobs installed now

/// Jobs in the LaunchAgents folders whose program belongs to something Revoke watches.
func checkInstalledJobs() {
    print("Installed launchd jobs")
    var found = 0
    for folder in [NSHomeDirectory() + "/Library/LaunchAgents", "/Library/LaunchAgents", "/Library/LaunchDaemons"] {
        for file in (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? [] where file.hasSuffix(".plist") {
            guard let job = NSDictionary(contentsOfFile: folder + "/" + file) as? [String: Any],
                  let program = (job["Program"] as? String) ?? (job["ProgramArguments"] as? [String])?.first else { continue }
            let resolved = URL(fileURLWithPath: program).resolvingSymlinksInPath().path
            let signed = signature(of: resolved)
            var owners = AgentCLI.matchIDs(signingID: signed.identifier, teamID: signed.team, path: resolved,
                                           arguments: job["ProgramArguments"] as? [String] ?? [])
            if let end = resolved.range(of: ".app/"), let app = bundleID(of: String(resolved[..<end.lowerBound]) + ".app"),
               isWatched(app) {
                // Stop App finds it by where it is; the network filter needs its signature.
                if owners.isEmpty, signed.identifier != app, signed.identifier?.hasPrefix(app + ".") != true,
                   !ordinaryHelpers.contains((resolved as NSString).lastPathComponent) {
                    gap("\(job["Label"] as? String ?? file) runs \(resolved), inside a watched app, but its connections aren't tied to it")
                }
                owners.insert(app)
            }
            guard !owners.isEmpty else { continue }
            found += 1
            note("\(job["Label"] as? String ?? file) runs \(resolved): \(owners.sorted().joined(separator: ", "))"
                 + (job["KeepAlive"] != nil ? " (kept alive)" : ""))
        }
    }
    if found == 0 { ok("none belong to a watched app or CLI") }
}

// MARK: - Run

var arguments = Array(CommandLine.arguments.dropFirst())
var registry = NSHomeDirectory() + "/.t3/caches/acp-registry/registry.json"
if let flag = arguments.firstIndex(of: "--registry"), flag + 1 < arguments.count {
    registry = arguments[flag + 1]
    arguments.removeSubrange(flag...flag + 1)
}
checkRegistry(registry)
var apps = arguments
if apps.isEmpty {
    // Every installed app Revoke watches by default.
    for folder in ["/Applications", NSHomeDirectory() + "/Applications"] {
        for file in (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? [] where file.hasSuffix(".app") {
            let path = folder + "/" + file
            if let id = bundleID(of: path), isWatched(id) { apps.append(path) }
        }
    }
    apps.sort()
}
for app in apps { checkApp(app) }
checkInstalledJobs()
print(gaps == 0 ? "\nNothing unaccounted for." : "\n\(gaps) \(gaps == 1 ? "gap" : "gaps").")
exit(gaps == 0 ? 0 : 1)

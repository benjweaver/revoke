import Foundation

/// Known coding-agent CLIs that can run standalone outside a desktop app bundle.
///
/// Bundle-backed CLIs reuse their real bundle ID (`com.t3tools.t3code`,
/// `com.anthropic.claude-code`) so they share a row with the app. Standalone CLIs
/// use a `cli:<slug>` key so their identity stays stable across versioned binary
/// paths while never being passed to `tccutil` (which only accepts bundle IDs).
struct AgentCLI: Hashable, Sendable, Identifiable {
    static let prefix = "cli:"

    struct SigningRule: Hashable, Sendable {
        let teamID: String?
        let identifier: String
        let requireOutsideAppBundle: Bool
    }

    let id: String
    let name: String
    let role: String
    let internetVendor: String?
    let signingRules: [SigningRule]
    let pathMarkers: [String]
    let commandNames: [String]
    /// Commands whose bare name collides with unrelated tools outside `~/.local/bin`
    /// (such as Homebrew's JSON viewer `fx`).
    let localBinOnlyNames: [String]
    let scriptMarkers: [String]
    let scriptCommandNames: [String]
    let installPaths: [String]

    var isBundleBacked: Bool { !id.hasPrefix(Self.prefix) }

    /// Standard directories where agent CLI binaries and shims are installed.
    private static let standardBinDirSuffixes = [
        "/.local/bin",
        "/opt/homebrew/bin",
        "/usr/local/bin",
        "/.bun/bin",
        "/.npm-global/bin",
        "/.volta/bin",
        "/.cargo/bin",
    ]

    private static let standardBinDirMarkers = [
        "/.local/bin/",
        "/opt/homebrew/bin/",
        "/opt/homebrew/cellar/",
        "/opt/homebrew/caskroom/",
        "/usr/local/bin/",
        "/usr/local/cellar/",
        "/usr/local/caskroom/",
        "/.bun/bin/",
        "/.npm-global/bin/",
        "/.volta/bin/",
        "/.cargo/bin/",
        "/node_modules/.bin/",
        "/.nvm/",
        "/.fnm/",
        "/.asdf/",
        "/.mise/",
        "/.pnpm/",
    ]

    private static let interpreterNames: Set<String> = [
        "node", "bun", "deno", "sh", "bash", "zsh", "env",
    ]

    private static let preloadFlags: Set<String> = [
        "-r", "--require", "--import", "--loader",
    ]

    static let all: [AgentCLI] = [
        AgentCLI(
            id: "com.t3tools.t3code",
            name: "T3 Code",
            role: "Runs coding agents",
            internetVendor: nil,
            signingRules: [],
            pathMarkers: ["/.t3/runtime/", "/.t3/bin/t3", "/.t3/tools/"],
            commandNames: ["t3"],
            localBinOnlyNames: [],
            scriptMarkers: ["/.t3/runtime/", "/.t3/bin/t3", "/.t3/tools/", "apps/server/dist/bin.mjs", "/node_modules/t3/"],
            scriptCommandNames: ["t3"],
            installPaths: ["~/.t3/bin/t3", "~/.local/bin/t3"]
        ),
        AgentCLI(
            id: "com.anthropic.claude-code",
            name: "Claude Code",
            role: "Runs Claude's Code tab",
            internetVendor: "com.anthropic",
            signingRules: [
                SigningRule(teamID: nil, identifier: "com.anthropic.claude-code", requireOutsideAppBundle: false),
            ],
            pathMarkers: ["/.local/share/claude/versions/", "/@anthropic-ai/claude-code/", "/claude-agent-acp/"],
            commandNames: ["claude", "claude-agent-acp"],
            localBinOnlyNames: [],
            scriptMarkers: ["/@anthropic-ai/claude-code/", "/.local/share/claude/versions/", "/claude-agent-acp/"],
            scriptCommandNames: ["claude", "claude-agent-acp"],
            installPaths: ["~/.local/bin/claude"]
        ),
        AgentCLI(
            id: "cli:codex",
            name: "Codex CLI",
            role: "OpenAI's coding agent CLI",
            internetVendor: "com.openai",
            signingRules: [
                SigningRule(teamID: "2DC432GLL2", identifier: "codex", requireOutsideAppBundle: true),
                SigningRule(teamID: "2DC432GLL2", identifier: "codex-code-mode-host", requireOutsideAppBundle: true),
                SigningRule(teamID: "2DC432GLL2", identifier: "codex-exec-server", requireOutsideAppBundle: true),
            ],
            pathMarkers: ["/.codex/", "/@openai/codex/", "/@agentclientprotocol/codex-acp/"],
            commandNames: ["codex", "codex-code-mode-host", "codex-exec-server", "codex-acp"],
            localBinOnlyNames: [],
            scriptMarkers: ["/@openai/codex/", "/.codex/", "/@agentclientprotocol/codex-acp/"],
            scriptCommandNames: ["codex", "codex-acp"],
            installPaths: ["~/.local/bin/codex", "~/.codex/packages/standalone/current/bin/codex"]
        ),
        AgentCLI(
            id: "cli:agy",
            name: "Antigravity CLI",
            role: "Google's coding agent CLI",
            internetVendor: nil,
            signingRules: [
                SigningRule(teamID: "EQHXZ8M8AV", identifier: "cli", requireOutsideAppBundle: true),
            ],
            pathMarkers: ["/.t3/tools/antigravity-acp/"],
            commandNames: ["agy", "antigravity"],
            localBinOnlyNames: [],
            scriptMarkers: ["/.t3/tools/antigravity-acp/"],
            scriptCommandNames: ["agy", "antigravity"],
            installPaths: ["~/.local/bin/agy"]
        ),
        AgentCLI(
            id: "cli:cursor-agent",
            name: "Cursor CLI",
            role: "Cursor's coding agent CLI",
            internetVendor: "com.todesktop.230313mzl4w4u92",
            signingRules: [],
            pathMarkers: ["/.local/share/cursor-agent/", "/.cursor-agents/", "/dist-package/cursor-agent"],
            commandNames: ["cursor-agent"],
            localBinOnlyNames: [],
            scriptMarkers: ["/.local/share/cursor-agent/", "/.cursor-agents/", "/dist-package/cursor-agent"],
            scriptCommandNames: ["cursor-agent"],
            installPaths: ["~/.local/bin/cursor-agent", "~/.local/bin/agent"]
        ),
        AgentCLI(
            id: "cli:grok",
            name: "Grok CLI",
            role: "Grok's coding agent CLI",
            internetVendor: nil,
            signingRules: [],
            pathMarkers: ["/.grok/agent-host-daemon", "/.grok/build-desktop", "/@xai-official/grok/"],
            commandNames: ["grok", "grok-cli", "grok-build"],
            localBinOnlyNames: [],
            scriptMarkers: ["/.grok/agent-host-daemon", "/.grok/build-desktop", "/@xai-official/grok/"],
            scriptCommandNames: ["grok", "grok-cli", "grok-build"],
            installPaths: ["~/.local/bin/grok", "~/.local/bin/grok-cli", "~/.local/bin/grok-build"]
        ),
        AgentCLI(
            id: "cli:copilot",
            name: "GitHub Copilot CLI",
            role: "GitHub's coding agent CLI",
            internetVendor: nil,
            signingRules: [],
            pathMarkers: ["/.copilot/", "/copilot-cli/", "/@github/copilot/"],
            commandNames: ["copilot"],
            localBinOnlyNames: [],
            scriptMarkers: ["/@github/copilot/", "/.copilot/", "/copilot-cli/"],
            scriptCommandNames: ["copilot"],
            installPaths: ["~/.local/bin/copilot"]
        ),
        AgentCLI(
            id: "cli:kiro",
            name: "Kiro CLI",
            role: "Kiro's coding agent CLI",
            internetVendor: nil,
            signingRules: [],
            pathMarkers: ["/.kiro/", "/kirocli/"],
            commandNames: ["kiro-cli"],
            localBinOnlyNames: [],
            scriptMarkers: ["/.kiro/", "/kirocli/"],
            scriptCommandNames: ["kiro-cli"],
            installPaths: ["~/.local/bin/kiro-cli"]
        ),
        AgentCLI(
            id: "cli:opencode",
            name: "OpenCode CLI",
            role: "OpenCode's coding agent CLI",
            internetVendor: nil,
            signingRules: [
                SigningRule(teamID: nil, identifier: "opencode", requireOutsideAppBundle: true),
            ],
            pathMarkers: ["/.opencode/", "/opencode-ai/"],
            commandNames: ["opencode"],
            localBinOnlyNames: [],
            scriptMarkers: ["/.opencode/", "/opencode-ai/"],
            scriptCommandNames: ["opencode"],
            installPaths: ["~/.local/bin/opencode", "~/.opencode/bin/opencode"]
        ),
        AgentCLI(
            id: "cli:pi",
            name: "Pi CLI",
            role: "Pi's coding agent CLI",
            internetVendor: nil,
            signingRules: [],
            pathMarkers: ["/pi-coding-agent/", "/.pi/", "/pi-acp/"],
            commandNames: ["pi-acp"],
            localBinOnlyNames: [],
            scriptMarkers: ["/pi-coding-agent/", "/.pi/", "/pi-acp/"],
            scriptCommandNames: ["pi", "pi-acp"],
            installPaths: ["~/.local/bin/pi", "~/.pi/bin/pi", "/opt/homebrew/bin/pi", "/usr/local/bin/pi",
                           "~/.bun/bin/pi", "~/.npm-global/bin/pi", "~/.volta/bin/pi"]
        ),
        AgentCLI(
            id: "cli:muse",
            name: "Muse Code",
            role: "Meta's coding agent CLI",
            internetVendor: nil,
            signingRules: [],
            pathMarkers: ["/.muse/"],
            commandNames: ["muse"],
            localBinOnlyNames: [],
            scriptMarkers: ["/.muse/"],
            scriptCommandNames: ["muse"],
            installPaths: ["~/.local/bin/muse"]
        ),
        AgentCLI(
            id: "cli:fx",
            name: "fx CLI",
            role: "Vercel's coding agent CLI",
            internetVendor: nil,
            signingRules: [],
            pathMarkers: ["/.fx/"],
            commandNames: [],
            localBinOnlyNames: ["fx"],
            scriptMarkers: ["/.fx/"],
            scriptCommandNames: [],
            installPaths: ["~/.local/bin/fx"]
        ),
        AgentCLI(
            id: "cli:devin",
            name: "Devin CLI",
            role: "Devin's coding agent CLI",
            internetVendor: nil,
            signingRules: [],
            pathMarkers: ["/.devin/", "/devin-cli/"],
            commandNames: ["devin"],
            localBinOnlyNames: [],
            scriptMarkers: ["/.devin/", "/devin-cli/"],
            scriptCommandNames: ["devin"],
            installPaths: ["~/.local/bin/devin"]
        ),
        AgentCLI(
            id: "cli:gemini",
            name: "Gemini CLI",
            role: "Google's Gemini coding CLI",
            internetVendor: nil,
            signingRules: [],
            pathMarkers: ["/@google/gemini-cli/", "/.gemini/"],
            commandNames: ["gemini"],
            localBinOnlyNames: [],
            scriptMarkers: ["/@google/gemini-cli/", "/.gemini/"],
            scriptCommandNames: ["gemini"],
            installPaths: ["~/.local/bin/gemini"]
        ),
        AgentCLI(
            id: "cli:droid",
            name: "Factory Droid CLI",
            role: "Factory's coding agent CLI",
            internetVendor: nil,
            signingRules: [],
            pathMarkers: ["/.factory/"],
            commandNames: [],
            localBinOnlyNames: ["droid"],
            scriptMarkers: ["/.factory/"],
            scriptCommandNames: [],
            installPaths: ["~/.local/bin/droid", "~/.factory/bin/droid"]
        ),
    ]

    static let byID: [String: AgentCLI] = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })
    static let standaloneIDs: [String] = all.filter { !$0.isBundleBacked }.map(\.id)

    static func isInterpreter(executablePath: String) -> Bool {
        let name = (executablePath as NSString).lastPathComponent.lowercased()
        return interpreterNames.contains(name) || name.hasPrefix("python")
    }

    /// Parses a `KERN_PROCARGS2` buffer into at most `maxArgs` command-line arguments.
    static func parseProcArgs2(_ data: Data, maxArgs: Int = 8) -> [String] {
        guard maxArgs > 0, data.count >= MemoryLayout<Int32>.size else { return [] }
        let bytes = [UInt8](data)
        let argc = Int(bytes.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) })
        guard argc > 0 else { return [] }
        var index = MemoryLayout<Int32>.size
        // Skip the kernel-recorded executable path and its trailing NUL padding.
        while index < bytes.count && bytes[index] != 0 { index += 1 }
        guard index < bytes.count else { return [] }
        while index < bytes.count && bytes[index] == 0 { index += 1 }
        var arguments: [String] = []
        arguments.reserveCapacity(min(argc, maxArgs))
        for _ in 0..<min(argc, maxArgs) {
            guard index < bytes.count else { break }
            let start = index
            while index < bytes.count && bytes[index] != 0 { index += 1 }
            if index > start {
                arguments.append(String(decoding: bytes[start..<index], as: UTF8.self))
            } else {
                arguments.append("")
            }
            index += 1
        }
        return arguments
    }

    /// Matches a process against every known coding-agent CLI using code-signing
    /// metadata, executable path, and (for interpreters) leading script arguments.
    static func matchIDs(signingID: String?, teamID: String?, path: String?, arguments: [String] = []) -> Set<String> {
        let normalizedPath = path.map { $0.replacingOccurrences(of: "\\", with: "/") }
        let loweredPath = normalizedPath?.lowercased()
        let interpreter = normalizedPath.map(isInterpreter(executablePath:)) ?? false
        var matched: Set<String> = []
        for cli in all {
            if cli.matches(signingID: signingID, teamID: teamID, loweredPath: loweredPath)
                || (interpreter && cli.matches(arguments: arguments)) {
                matched.insert(cli.id)
            }
        }
        return matched
    }

    /// Maps a tool path (such as one from TCC or Local Network) to its canonical CLI
    /// or bundle-backed ID, resolving symlinks when the file exists.
    static func canonicalKey(forPath rawPath: String) -> String? {
        let candidate = resolveSymlinksIfPresent(rawPath)
        return matchIDs(signingID: nil, teamID: nil, path: candidate).sorted().first
    }

    /// Returns an installed executable path for `id`, or nil if none matches strictly.
    static func installedPath(for id: String, home: String = NSHomeDirectory(), fileManager: FileManager = .default) -> String? {
        guard let cli = byID[id] else { return nil }
        var candidates: [String] = cli.installPaths.map { path in
            path.hasPrefix("~/") ? home + String(path.dropFirst()) : path
        }
        for name in cli.commandNames {
            for dir in standardBinDirSuffixes {
                let root = dir.hasPrefix("/.") ? home + dir : dir
                candidates.append(root + "/" + name)
            }
        }
        for name in cli.localBinOnlyNames {
            candidates.append(home + "/.local/bin/" + name)
        }
        var seen = Set<String>()
        for candidate in candidates where seen.insert(candidate).inserted {
            guard fileManager.isExecutableFile(atPath: candidate) else { continue }
            let resolved = resolveSymlinksIfPresent(candidate)
            if cli.matches(signingID: nil, teamID: nil, loweredPath: resolved.lowercased()) {
                return candidate
            }
        }
        return nil
    }

    private func matches(signingID: String?, teamID: String?, loweredPath: String?) -> Bool {
        if let signingID {
            for rule in signingRules where rule.identifier == signingID {
                if let requiredTeam = rule.teamID, requiredTeam != teamID { continue }
                if rule.requireOutsideAppBundle, loweredPath?.contains(".app/") == true { continue }
                return true
            }
        }
        guard let loweredPath else { return false }
        if pathMarkers.contains(where: { loweredPath.contains($0.lowercased()) }) { return true }
        let baseName = (loweredPath as NSString).lastPathComponent
        if !loweredPath.contains(".app/") {
            if commandNames.contains(baseName), Self.isInStandardBinDir(loweredPath) { return true }
            if localBinOnlyNames.contains(baseName), loweredPath.hasSuffix("/.local/bin/" + baseName) { return true }
        }
        return false
    }

    private func matches(arguments: [String]) -> Bool {
        guard arguments.count > 1, !scriptMarkers.isEmpty || !scriptCommandNames.isEmpty else { return false }
        var afterPreloadFlag = false
        for arg in arguments.dropFirst().prefix(8) {
            if afterPreloadFlag {
                afterPreloadFlag = false
                if Self.matchesScriptMarker(arg, markers: scriptMarkers) { return true }
                continue
            }
            if Self.preloadFlags.contains(arg) {
                afterPreloadFlag = true
                continue
            }
            if arg.hasPrefix("-") { continue }
            guard arg.contains("/") else { continue }
            let lowered = arg.lowercased()
            if Self.matchesScriptMarker(lowered, markers: scriptMarkers) { return true }
            if !lowered.contains(".app/"), Self.isInStandardBinDir(lowered) {
                let name = Self.stripScriptExtension((lowered as NSString).lastPathComponent)
                if scriptCommandNames.contains(name) { return true }
            }
        }
        return false
    }

    private static func matchesScriptMarker(_ value: String, markers: [String]) -> Bool {
        guard !markers.isEmpty else { return false }
        let lowered = value.lowercased()
        return markers.contains { lowered.contains($0.lowercased()) }
    }

    private static func isInStandardBinDir(_ loweredPath: String) -> Bool {
        standardBinDirMarkers.contains { loweredPath.contains($0) }
    }

    private static func stripScriptExtension(_ fileName: String) -> String {
        for ext in [".mjs", ".cjs", ".js"] where fileName.hasSuffix(ext) {
            return String(fileName.dropLast(ext.count))
        }
        return fileName
    }

    private static func resolveSymlinksIfPresent(_ path: String) -> String {
        guard FileManager.default.fileExists(atPath: path) else { return path }
        return URL(fileURLWithPath: path).resolvingSymlinksInPath().path
    }
}

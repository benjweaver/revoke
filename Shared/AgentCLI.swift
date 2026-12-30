import Foundation

/// Known coding-agent CLIs that can run standalone outside a desktop app bundle.
///
/// Bundle-backed CLIs reuse their real bundle ID (`com.t3tools.t3code`,
/// `com.anthropic.claude-code`) so they share a row with the app. Standalone CLIs
/// use a `cli:<slug>` key so their identity stays stable across versioned binary
/// paths while never being passed to `tccutil` (which only accepts bundle IDs).
///
/// T3 Code installs the agents in its ACP Registry under `~/.t3/tools/<registry id>/`,
/// and keeps its background service's runtime under `~/.t3/runtime/`. Everything in
/// either belongs to T3 Code's row. A copy of a CLI listed here also belongs to that
/// CLI's own row, by its registry ID, so blocking Gemini CLI blocks the copy T3 Code
/// installed as well as the one on the PATH.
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
    /// The markers lowercased and as bytes, worked out once: the network filter runs
    /// these against every process behind a connection, and the panel against every
    /// process on the Mac, so the search has to be cheap.
    private let pathMarkerBytes: [[UInt8]]
    private let scriptMarkerBytes: [[UInt8]]

    init(id: String, name: String, role: String, internetVendor: String?, signingRules: [SigningRule],
         pathMarkers: [String], commandNames: [String], localBinOnlyNames: [String],
         scriptMarkers: [String], scriptCommandNames: [String], installPaths: [String]) {
        self.id = id
        self.name = name
        self.role = role
        self.internetVendor = internetVendor
        self.signingRules = signingRules
        self.pathMarkers = pathMarkers
        self.commandNames = commandNames
        self.localBinOnlyNames = localBinOnlyNames
        self.scriptMarkers = scriptMarkers
        self.scriptCommandNames = scriptCommandNames
        self.installPaths = installPaths
        pathMarkerBytes = pathMarkers.map { Array($0.lowercased().utf8) }
        scriptMarkerBytes = scriptMarkers.map { Array($0.lowercased().utf8) }
    }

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

    private static let standardBinDirMarkers: [[UInt8]] = [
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
    ].map { Array($0.utf8) }

    private static let appBundleMarker = Array(".app/".utf8)
    private static let localBinSuffix = Array("/.local/bin/".utf8)

    private static let interpreterNames: Set<String> = [
        "node", "bun", "deno", "sh", "bash", "zsh", "env",
    ]

    private static let preloadFlags: Set<String> = [
        "-r", "--require", "--import", "--loader",
    ]

    /// Interpreters that take a command to run as text, after `-c`.
    private static let shellNames: Set<String> = ["sh", "bash", "zsh"]

    /// T3 Code, and the CLIs it has drivers for or that Revoke has watched since 1.9.0.
    static let providers: [AgentCLI] = [
        AgentCLI(
            id: "com.t3tools.t3code",
            name: "T3 Code",
            role: "Runs coding agents",
            internetVendor: nil,
            // The runtime T3 Code's background service runs, wherever its data folder is.
            signingRules: [
                SigningRule(teamID: "ARK85ZXQ4Z", identifier: "t3", requireOutsideAppBundle: true),
            ],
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
            pathMarkers: ["/.local/share/claude/versions/", "/@anthropic-ai/claude-code/", "/claude-agent-acp/",
                          "/.t3/tools/claude-acp/"],
            commandNames: ["claude", "claude-agent-acp"],
            localBinOnlyNames: [],
            scriptMarkers: ["/@anthropic-ai/claude-code/", "/.local/share/claude/versions/", "/claude-agent-acp/",
                            "/.t3/tools/claude-acp/"],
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
            pathMarkers: ["/.codex/", "/@openai/codex/", "/@agentclientprotocol/codex-acp/", "/.t3/tools/codex-acp/"],
            commandNames: ["codex", "codex-code-mode-host", "codex-exec-server", "codex-acp"],
            localBinOnlyNames: [],
            scriptMarkers: ["/@openai/codex/", "/.codex/", "/@agentclientprotocol/codex-acp/", "/.t3/tools/codex-acp/"],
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
            // The CLI itself is Node running index.js beside it; the worker is Cursor's own.
            signingRules: [
                SigningRule(teamID: "DCNK4UB866", identifier: "com.anysphere.cursor-agent-worker", requireOutsideAppBundle: true),
            ],
            pathMarkers: ["/.local/share/cursor-agent/", "/.cursor-agents/", "/dist-package/cursor-agent", "/.t3/tools/cursor/"],
            commandNames: ["cursor-agent"],
            localBinOnlyNames: [],
            scriptMarkers: ["/.local/share/cursor-agent/", "/.cursor-agents/", "/dist-package/cursor-agent", "/.t3/tools/cursor/"],
            scriptCommandNames: ["cursor-agent"],
            installPaths: ["~/.local/bin/cursor-agent", "~/.local/bin/agent"]
        ),
        AgentCLI(
            id: "cli:grok",
            name: "Grok CLI",
            role: "Grok's coding agent CLI",
            internetVendor: nil,
            signingRules: [
                SigningRule(teamID: "5Y6N3AJ54S", identifier: "xai-grok-pager", requireOutsideAppBundle: true),
            ],
            // x.ai's installer keeps the binary in ~/.grok/downloads and links it from
            // ~/.grok/bin; npm's package runs one from @xai-official/grok-darwin-arm64.
            pathMarkers: ["/.grok/agent-host-daemon", "/.grok/build-desktop", "/.grok/bin/", "/.grok/downloads/",
                          "/@xai-official/grok/", "/@xai-official/grok-darwin-", "/.t3/tools/grok-build/"],
            commandNames: ["grok", "grok-cli", "grok-build"],
            localBinOnlyNames: [],
            scriptMarkers: ["/.grok/agent-host-daemon", "/.grok/build-desktop", "/.grok/bin/", "/.grok/downloads/",
                            "/@xai-official/grok/", "/@xai-official/grok-darwin-", "/.t3/tools/grok-build/"],
            scriptCommandNames: ["grok", "grok-cli", "grok-build"],
            installPaths: ["~/.grok/bin/grok", "~/.local/bin/grok", "~/.local/bin/grok-cli", "~/.local/bin/grok-build"]
        ),
        AgentCLI(
            id: "cli:copilot",
            name: "GitHub Copilot CLI",
            role: "GitHub's coding agent CLI",
            internetVendor: nil,
            signingRules: [
                SigningRule(teamID: "VEKTX9H2N7", identifier: "copilot", requireOutsideAppBundle: true),
            ],
            pathMarkers: ["/.copilot/", "/copilot-cli/", "/@github/copilot/", "/@github/copilot-darwin-",
                          "/.t3/tools/github-copilot-cli/"],
            commandNames: ["copilot"],
            localBinOnlyNames: [],
            scriptMarkers: ["/@github/copilot/", "/.copilot/", "/copilot-cli/", "/.t3/tools/github-copilot-cli/"],
            scriptCommandNames: ["copilot"],
            installPaths: ["~/.local/bin/copilot"]
        ),
        AgentCLI(
            id: "cli:kiro",
            name: "Kiro CLI",
            role: "Kiro's coding agent CLI",
            internetVendor: nil,
            // Kiro's installer puts these in ~/.local/bin; its disk image puts them inside
            // Kiro CLI.app, where they're still what you run from a terminal.
            signingRules: [
                SigningRule(teamID: "94KV3E626L", identifier: "kiro-cli", requireOutsideAppBundle: false),
                SigningRule(teamID: "94KV3E626L", identifier: "kiro-cli-chat", requireOutsideAppBundle: false),
                SigningRule(teamID: "94KV3E626L", identifier: "kiro-cli-term", requireOutsideAppBundle: false),
            ],
            pathMarkers: ["/.kiro/", "/kirocli/", "/.t3/tools/kiro/"],
            commandNames: ["kiro-cli", "kiro-cli-chat"],
            localBinOnlyNames: [],
            scriptMarkers: ["/.kiro/", "/kirocli/", "/.t3/tools/kiro/"],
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
            pathMarkers: ["/.opencode/", "/opencode-ai/", "/.t3/tools/opencode/", "/.t3/tools/opencode-v2/"],
            commandNames: ["opencode"],
            localBinOnlyNames: [],
            scriptMarkers: ["/.opencode/", "/opencode-ai/", "/.t3/tools/opencode/", "/.t3/tools/opencode-v2/"],
            scriptCommandNames: ["opencode"],
            installPaths: ["~/.local/bin/opencode", "~/.opencode/bin/opencode"]
        ),
        AgentCLI(
            id: "cli:pi",
            name: "Pi CLI",
            role: "Pi's coding agent CLI",
            internetVendor: nil,
            signingRules: [],
            pathMarkers: ["/pi-coding-agent/", "/.pi/", "/pi-acp/", "/.t3/tools/pi-acp/"],
            commandNames: ["pi-acp"],
            localBinOnlyNames: [],
            scriptMarkers: ["/pi-coding-agent/", "/.pi/", "/pi-acp/", "/.t3/tools/pi-acp/"],
            scriptCommandNames: ["pi", "pi-acp"],
            installPaths: ["~/.local/bin/pi", "~/.pi/bin/pi", "/opt/homebrew/bin/pi", "/usr/local/bin/pi",
                           "~/.bun/bin/pi", "~/.npm-global/bin/pi", "~/.volta/bin/pi"]
        ),
        AgentCLI(
            id: "cli:muse",
            name: "Muse Code",
            role: "Meta's coding agent CLI",
            internetVendor: nil,
            signingRules: [
                SigningRule(teamID: "V9WTTPBFK9", identifier: "muse-arm64", requireOutsideAppBundle: true),
            ],
            pathMarkers: ["/.muse/", "/.t3/tools/muse-code/"],
            commandNames: ["muse"],
            localBinOnlyNames: [],
            scriptMarkers: ["/.muse/", "/.t3/tools/muse-code/"],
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
            // Not inside an app: Devin Desktop bundles the same binary, as part of itself.
            signingRules: [
                SigningRule(teamID: "83Z2LHX6XW", identifier: "devin", requireOutsideAppBundle: true),
            ],
            // Devin's installer keeps versions in ~/.local/share/devin and links
            // ~/.local/bin/devin to the current one.
            pathMarkers: ["/.devin/", "/devin-cli/", "/.local/share/devin/", "/.t3/tools/devin/"],
            commandNames: ["devin"],
            localBinOnlyNames: [],
            scriptMarkers: ["/.devin/", "/devin-cli/", "/.local/share/devin/", "/.t3/tools/devin/"],
            scriptCommandNames: ["devin"],
            installPaths: ["~/.local/bin/devin"]
        ),
        AgentCLI(
            id: "cli:gemini",
            name: "Gemini CLI",
            role: "Google's Gemini coding CLI",
            internetVendor: nil,
            signingRules: [],
            pathMarkers: ["/@google/gemini-cli/", "/.gemini/", "/.t3/tools/gemini/"],
            commandNames: ["gemini"],
            localBinOnlyNames: [],
            scriptMarkers: ["/@google/gemini-cli/", "/.gemini/", "/.t3/tools/gemini/"],
            scriptCommandNames: ["gemini"],
            installPaths: ["~/.local/bin/gemini"]
        ),
        AgentCLI(
            id: "cli:droid",
            name: "Factory Droid CLI",
            role: "Factory's coding agent CLI",
            internetVendor: nil,
            signingRules: [
                SigningRule(teamID: "SW6TL4V6Q5", identifier: "droid", requireOutsideAppBundle: true),
            ],
            pathMarkers: ["/.factory/", "/@factory/cli-darwin-", "/.t3/tools/factory-droid/"],
            commandNames: [],
            localBinOnlyNames: ["droid"],
            scriptMarkers: ["/.factory/", "/@factory/cli-darwin-", "/.t3/tools/factory-droid/"],
            scriptCommandNames: [],
            installPaths: ["~/.local/bin/droid", "~/.factory/bin/droid"]
        ),
    ]

    /// The other agents in the ACP Registry, which T3 Code can install and run and which
    /// people also install by themselves. Each entry goes only as far as its evidence:
    ///
    /// - `registry` is the agent's ID in the registry, so the folder T3 Code installs it
    ///   in under `~/.t3/tools/`.
    /// - `signing` is the identifier and team read from the developer's own macOS
    ///   release, where it is signed with a Developer ID. It holds wherever the binary
    ///   is installed. Releases signed ad hoc have none to go by.
    /// - `folders` are where the developer's installer, npm, uv, or pipx puts it.
    /// - `commands` are names matched in the usual bin folders. A name another tool
    ///   already has is left out, so Homebrew's `goose` (database migrations), `amp` (a
    ///   text editor), and a project's own `bob` aren't taken for agents. Those are
    ///   found by signature or folder, or not at all outside T3 Code.
    private static func registryAgent(
        _ slug: String, _ name: String, by maker: String?, registry: [String],
        signing: [SigningRule] = [], folders: [String] = [], commands: [String] = [],
        localBinOnly: [String] = [], installPaths: [String] = []
    ) -> AgentCLI {
        let markers = registry.map { "/.t3/tools/\($0)/" } + folders
        return AgentCLI(
            id: prefix + slug, name: name, role: maker.map { "\($0)'s coding agent CLI" } ?? "Coding agent CLI",
            internetVendor: nil, signingRules: signing, pathMarkers: markers, commandNames: commands,
            localBinOnlyNames: localBinOnly, scriptMarkers: markers, scriptCommandNames: commands,
            installPaths: installPaths)
    }

    private static func developerID(_ team: String, _ identifier: String, anywhere: Bool = false) -> SigningRule {
        SigningRule(teamID: team, identifier: identifier, requireOutsideAppBundle: !anywhere)
    }

    /// Where uv and pipx keep a Python tool, whose interpreter is the first thing on
    /// its command line.
    private static func pythonTool(_ package: String) -> [String] {
        ["/uv/tools/\(package)/", "/pipx/venvs/\(package)/"]
    }

    static let registryAgents: [AgentCLI] = [
        registryAgent("amp", "Amp", by: "Amp", registry: ["amp-acp"],
                      signing: [developerID("PZT9BJUAA5", "com.ampcode.amp.cli")],
                      folders: ["/.amp/bin/", "/@sourcegraph/amp/"], commands: ["amp-acp"],
                      installPaths: ["~/.amp/bin/amp"]),
        registryAgent("auggie", "Auggie CLI", by: "Augment Code", registry: ["auggie"],
                      folders: ["/@augmentcode/auggie/"], commands: ["auggie"]),
        registryAgent("autohand", "Autohand Code", by: "Autohand", registry: ["autohand"],
                      signing: [developerID("J59GX2DRN2", "autohand-macos-arm64")], commands: ["autohand"]),
        registryAgent("bob", "Bob", by: "IBM", registry: ["bob"], folders: ["/@ibm/bob/"]),
        registryAgent("cline", "Cline", by: "Cline", registry: ["cline"],
                      folders: ["/node_modules/cline/", "/@cline/cli-darwin-"], commands: ["cline"]),
        registryAgent("codebuddy", "CodeBuddy Code", by: "Tencent", registry: ["codebuddy-code"],
                      folders: ["/@tencent-ai/codebuddy-code/"], commands: ["codebuddy", "codebuddy-code"]),
        registryAgent("cortex", "Cortex Code", by: "Snowflake", registry: ["cortex-code"],
                      signing: [developerID("W4NT6CRQ7U", "cortex")]),
        registryAgent("corust", "Corust Agent", by: "Corust", registry: ["corust-agent"], commands: ["corust-agent-acp"]),
        registryAgent("crow", "crow-cli", by: nil, registry: ["crow-cli"], commands: ["crow-cli"]),
        registryAgent("deepagents", "DeepAgents", by: "LangChain", registry: ["deepagents"],
                      folders: ["/node_modules/deepagents-acp/"], commands: ["deepagents-acp"]),
        registryAgent("dimcode", "DimCode", by: "DimCode", registry: ["dimcode"],
                      folders: ["/node_modules/dimcode/", "/node_modules/dimcode-darwin-"], commands: ["dimcode"]),
        registryAgent("dirac", "Dirac", by: "Dirac", registry: ["dirac"], folders: ["/node_modules/dirac-cli/"]),
        registryAgent("duo", "GitLab Duo", by: "GitLab", registry: ["gitlab-duo"],
                      // GitLab ships it with the compiler's default identifier, so the team is what tells.
                      signing: [developerID("W6RC2CZR58", "a.out")]),
        registryAgent("fast-agent", "fast-agent", by: nil, registry: ["fast-agent"],
                      folders: pythonTool("fast-agent-acp"), commands: ["fast-agent-acp"]),
        registryAgent("glm", "GLM Agent", by: nil, registry: ["glm-acp-agent"],
                      folders: ["/node_modules/glm-acp-agent/"], commands: ["glm-acp-agent"]),
        registryAgent("goose", "goose", by: "Block", registry: ["goose"],
                      // Block's installer puts it in ~/.local/bin; Homebrew's is block-goose-cli.
                      folders: ["/block-goose-cli/"], localBinOnly: ["goose"]),
        registryAgent("harn", "Harn", by: "Burin Labs", registry: ["harn"],
                      signing: [developerID("8SXG5TMV2X", "harn")]),
        registryAgent("junie", "Junie", by: "JetBrains", registry: ["junie"],
                      // Ships as junie.app, run from the command line.
                      signing: [developerID("2ZEFAR8TH3", "com.intellij.ml.llm.matterhorn.ej.app.cli.standalone", anywhere: true)],
                      commands: ["junie"]),
        registryAgent("kilo", "Kilo", by: "Kilo", registry: ["kilo"],
                      folders: ["/@kilocode/cli/", "/@kilocode/cli-darwin-"], commands: ["kilocode"]),
        registryAgent("kimchi", "Kimchi", by: "Kimchi", registry: ["kimchi"],
                      signing: [developerID("3RB98S553Y", "kimchi")]),
        registryAgent("kimi", "Kimi Code", by: "Moonshot AI", registry: ["kimi", "kimi-code"],
                      signing: [developerID("2J9472RW75", "kimi")],
                      folders: ["/@moonshot-ai/kimi-code/"] + pythonTool("kimi-cli"), commands: ["kimi"]),
        registryAgent("minimax", "MiniMax Code", by: "MiniMax", registry: ["minimax-code"],
                      folders: ["/@minimax-ai/code-acp/"]),
        registryAgent("minion", "Minion Code", by: nil, registry: ["minion-code"],
                      folders: pythonTool("minion-code"), commands: ["minion-code"]),
        registryAgent("nova", "Nova", by: "Compass", registry: ["nova"], folders: ["/@compass-ai/nova/"]),
        registryAgent("poolside", "Poolside", by: "Poolside", registry: ["poolside"],
                      signing: [developerID("SDHHA3W3SF", "pool-darwin-arm64")]),
        registryAgent("qoder", "Qoder CLI", by: "Qoder", registry: ["qoder"],
                      folders: ["/@qoder-ai/qodercli/"], commands: ["qodercli", "qoder"]),
        registryAgent("qwen", "Qwen Code", by: "Alibaba", registry: ["qwen-code"],
                      folders: ["/@qwen-code/qwen-code/"], commands: ["qwen"]),
        registryAgent("sigit", "siGit Code", by: "smbCloud", registry: ["sigit"],
                      folders: ["/@smbcloud/sigit/", "/@smbcloud/sigit-darwin-"], commands: ["sigit"]),
        registryAgent("stakpak", "Stakpak", by: "Stakpak", registry: ["stakpak"], commands: ["stakpak"]),
        registryAgent("vibe", "Mistral Vibe", by: "Mistral", registry: ["mistral-vibe"],
                      folders: pythonTool("mistral-vibe"), commands: ["vibe-acp"]),
        registryAgent("vtcode", "VT Code", by: nil, registry: ["vtcode"], commands: ["vtcode"]),
    ]

    /// Editors' remote tunnels. `code tunnel service install` has launchd run the
    /// editor's tunnel program at login and keep it alive, with the editor closed, and
    /// whoever connects gets the editor's agents on this Mac. launchd starts it, so
    /// nothing ties its connections to the editor but this: the program's signature,
    /// read from each editor's own release.
    private static func tunnel(_ bundleID: String, _ name: String, team: String, identifier: String) -> AgentCLI {
        AgentCLI(id: bundleID, name: name, role: "Includes its remote tunnel", internetVendor: nil,
                 signingRules: [SigningRule(teamID: team, identifier: identifier, requireOutsideAppBundle: false)],
                 pathMarkers: [], commandNames: [], localBinOnlyNames: [], scriptMarkers: [], scriptCommandNames: [],
                 installPaths: [])
    }

    static let appServices: [AgentCLI] = [
        tunnel("com.microsoft.VSCode", "Visual Studio Code", team: "UBF8T346G9", identifier: "code-tunnel"),
        tunnel("com.microsoft.VSCodeInsiders", "Visual Studio Code - Insiders", team: "UBF8T346G9", identifier: "code-tunnel-insiders"),
        tunnel("com.vscodium", "VSCodium", team: "VC39D2VNQ7", identifier: "codium-tunnel"),
        tunnel("com.todesktop.230313mzl4w4u92", "Cursor", team: "VDXQ22DGB9", identifier: "cursor-tunnel"),
        tunnel("com.void", "Void", team: "ZUZ6WG9BCN", identifier: "void-tunnel"),
    ]

    /// The CLIs that get a row of their own when installed: T3 Code's own providers,
    /// then the registry's others.
    static let listed: [AgentCLI] = providers + registryAgents

    /// Everything Revoke recognizes by signature, path, or script.
    static let all: [AgentCLI] = listed + appServices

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
        let facts = path.map { PathFacts($0, normalizingBackslashes: true) }
        let scripts = facts.map { isInterpreter(executablePath: $0.baseName) } == true
            ? scriptArguments(arguments, isShell: facts.map { shellNames.contains($0.baseName) } == true) : []
        var matched: Set<String> = []
        for cli in all where cli.matches(signingID: signingID, teamID: teamID, path: facts) || cli.matches(scripts: scripts) {
            matched.insert(cli.id)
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
            if cli.matches(signingID: nil, teamID: nil, path: PathFacts(resolved, normalizingBackslashes: false)) {
                return candidate
            }
        }
        return nil
    }

    /// A path lowercased once, with what every CLI's rules ask of it worked out once
    /// rather than again for each CLI.
    private struct PathFacts {
        let bytes: [UInt8]
        /// The last path component, lowercased.
        let baseName: String
        let isInAppBundle: Bool
        let isInStandardBinDir: Bool
        /// Whether the file sits directly in a `.local/bin` folder.
        let isInLocalBin: Bool

        init(_ path: String, normalizingBackslashes: Bool) {
            var bytes = Array(path.lowercased().utf8)
            if normalizingBackslashes {
                for index in bytes.indices where bytes[index] == UInt8(ascii: "\\") { bytes[index] = UInt8(ascii: "/") }
            }
            self.bytes = bytes
            var end = bytes.count
            while end > 1, bytes[end - 1] == UInt8(ascii: "/") { end -= 1 }
            let start = bytes[..<end].lastIndex(of: UInt8(ascii: "/")).map { $0 + 1 } ?? 0
            baseName = String(decoding: bytes[start..<end], as: UTF8.self)
            isInAppBundle = AgentCLI.contains(bytes, AgentCLI.appBundleMarker)
            isInStandardBinDir = AgentCLI.standardBinDirMarkers.contains { AgentCLI.contains(bytes, $0) }
            isInLocalBin = bytes[..<start].suffix(AgentCLI.localBinSuffix.count).elementsEqual(AgentCLI.localBinSuffix)
        }
    }

    /// One of an interpreter's leading arguments that could name the script it runs.
    private struct ScriptArgument {
        let bytes: [UInt8]
        /// The script's name without its extension, when it sits in a standard bin
        /// folder outside an app. Nil for a preloaded module, which only markers match.
        let commandName: String?
    }

    /// The arguments worth looking at, lowercased once: paths, and whatever follows a
    /// preload flag such as `--require`.
    ///
    /// A shell's `-c` takes the command itself as text, which is not a script's path:
    /// `sh -c "cat ~/.codex/config.toml"` only mentions Codex's folder, and the shell
    /// isn't Codex for it. Whatever that command starts is looked at as its own
    /// process. The arguments after the text are still paths the shell was handed.
    private static func scriptArguments(_ arguments: [String], isShell: Bool) -> [ScriptArgument] {
        guard arguments.count > 1 else { return [] }
        var result: [ScriptArgument] = []
        // The interpreter as the script's first line names it. uv and pipx give each
        // Python tool an interpreter in a folder of its own, so that path says which
        // tool this is when the script's own path (~/.local/bin/vibe) doesn't.
        if let interpreter = arguments.first, interpreter.contains("/") {
            result.append(ScriptArgument(bytes: Array(interpreter.lowercased().utf8), commandName: nil))
        }
        var afterPreloadFlag = false
        var afterCommandFlag = false
        for arg in arguments.dropFirst().prefix(8) {
            if afterCommandFlag {
                afterCommandFlag = false
                continue
            }
            if afterPreloadFlag {
                afterPreloadFlag = false
                result.append(ScriptArgument(bytes: Array(arg.lowercased().utf8), commandName: nil))
                continue
            }
            if preloadFlags.contains(arg) {
                afterPreloadFlag = true
                continue
            }
            // "-c", or a group of one-letter options that ends in it, such as "-lc".
            if isShell, arg.hasPrefix("-"), !arg.hasPrefix("--"), arg.hasSuffix("c") {
                afterCommandFlag = true
                continue
            }
            if arg.hasPrefix("-") { continue }
            let facts = PathFacts(arg, normalizingBackslashes: false)
            guard facts.bytes.contains(UInt8(ascii: "/")) else { continue }
            let inBinDir = !facts.isInAppBundle && facts.isInStandardBinDir
            result.append(ScriptArgument(bytes: facts.bytes, commandName: inBinDir ? stripScriptExtension(facts.baseName) : nil))
        }
        return result
    }

    private func matches(signingID: String?, teamID: String?, path: PathFacts?) -> Bool {
        if let signingID {
            for rule in signingRules where rule.identifier == signingID {
                if let requiredTeam = rule.teamID, requiredTeam != teamID { continue }
                if rule.requireOutsideAppBundle, path?.isInAppBundle == true { continue }
                return true
            }
        }
        guard let path else { return false }
        if pathMarkerBytes.contains(where: { Self.contains(path.bytes, $0) }) { return true }
        if !path.isInAppBundle {
            if path.isInStandardBinDir, commandNames.contains(path.baseName) { return true }
            if path.isInLocalBin, localBinOnlyNames.contains(path.baseName) { return true }
        }
        return false
    }

    private func matches(scripts: [ScriptArgument]) -> Bool {
        scripts.contains { script in
            scriptMarkerBytes.contains { Self.contains(script.bytes, $0) }
                || script.commandName.map(scriptCommandNames.contains) == true
        }
    }

    /// Whether `needle` occurs in `haystack`, byte for byte. Paths are short and the
    /// markers few, so a plain scan beats bridging each one to Foundation.
    private static func contains(_ haystack: [UInt8], _ needle: [UInt8]) -> Bool {
        guard let first = needle.first, haystack.count >= needle.count else { return false }
        let last = haystack.count - needle.count
        var index = 0
        while index <= last {
            if haystack[index] == first {
                var offset = 1
                while offset < needle.count, haystack[index + offset] == needle[offset] { offset += 1 }
                if offset == needle.count { return true }
            }
            index += 1
        }
        return false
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

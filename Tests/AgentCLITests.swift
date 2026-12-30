import Foundation
import Testing

struct AgentCLITests {
    @Test func catalogContainsAllExpectedCLIsWithUniqueIDs() {
        let ids = AgentCLI.all.map(\.id)
        #expect(Set(ids).count == ids.count)
        let expected: Set<String> = [
            "com.t3tools.t3code", "com.anthropic.claude-code",
            "cli:codex", "cli:agy", "cli:cursor-agent", "cli:grok", "cli:copilot",
            "cli:kiro", "cli:opencode", "cli:pi", "cli:muse", "cli:fx",
            "cli:devin", "cli:gemini", "cli:droid",
        ]
        #expect(Set(AgentCLI.providers.map(\.id)) == expected)
        #expect(AgentCLI.registryAgents.count == 31)
        #expect(AgentCLI.listed.count == expected.count + 31)
        // Editors' tunnels belong to the editor's own row, and add none.
        #expect(Set(AgentCLI.appServices.map(\.id)).isSubset(of: Set(Client.watchedApps)))
        #expect(ids.count == AgentCLI.listed.count + AgentCLI.appServices.count)
        #expect(AgentCLI.byID["com.t3tools.t3code"]?.isBundleBacked == true)
        #expect(AgentCLI.byID["com.anthropic.claude-code"]?.isBundleBacked == true)
        #expect(AgentCLI.standaloneIDs.count == 13 + 31)
        #expect(AgentCLI.standaloneIDs.allSatisfy { $0.hasPrefix(AgentCLI.prefix) })
    }

    @Test func matchesEveryCLIBySigningOrPath() {
        let cases: [(signingID: String?, teamID: String?, path: String?, expected: String)] = [
            (nil, nil, "/Users/test/.t3/bin/t3", "com.t3tools.t3code"),
            (nil, nil, "/Users/test/.t3/runtime/versions/0.1.18/t3", "com.t3tools.t3code"),
            // The copy launchd runs for T3 Code's background service.
            (nil, nil, "/Users/test/.t3/runtime/launcher/t3", "com.t3tools.t3code"),
            (nil, nil, "/Users/test/.t3/tools/cloudflared/2026.12.2/darwin-arm64/cloudflared", "com.t3tools.t3code"),
            (nil, nil, "/Users/test/.t3/tools/amp-acp/0.14.0/amp-acp", "com.t3tools.t3code"),
            ("com.anthropic.claude-code", "Q6L2SF6YDW", "/Users/test/.local/share/claude/versions/2.1.358", "com.anthropic.claude-code"),
            (nil, nil, "/Users/test/.local/bin/claude", "com.anthropic.claude-code"),
            (nil, nil, "/Users/test/.local/bin/claude-agent-acp", "com.anthropic.claude-code"),
            ("codex", "2DC432GLL2", "/usr/local/something/bin", "cli:codex"),
            ("codex-code-mode-host", "2DC432GLL2", "/usr/local/something/bin", "cli:codex"),
            ("codex-exec-server", "2DC432GLL2", "/usr/local/something/bin", "cli:codex"),
            (nil, nil, "/Users/test/.codex/packages/standalone/current/bin/codex", "cli:codex"),
            (nil, nil, "/opt/homebrew/lib/node_modules/@agentclientprotocol/codex-acp/bin/codex-acp", "cli:codex"),
            (nil, nil, "/Users/test/.local/bin/codex-acp", "cli:codex"),
            ("cli", "EQHXZ8M8AV", "/Users/test/.local/bin/agy", "cli:agy"),
            (nil, nil, "/Users/test/.local/bin/agy", "cli:agy"),
            (nil, nil, "/Users/test/.t3/tools/antigravity-acp/darwin-arm64/versions/1.6.2/antigravity", "cli:agy"),
            (nil, nil, "/opt/homebrew/bin/antigravity", "cli:agy"),
            (nil, nil, "/Users/test/.local/share/cursor-agent/versions/1.0/cursor-agent", "cli:cursor-agent"),
            (nil, nil, "/Users/test/.local/bin/cursor-agent", "cli:cursor-agent"),
            (nil, nil, "/Users/test/dist-package/cursor-agent", "cli:cursor-agent"),
            (nil, nil, "/Users/test/.local/bin/grok", "cli:grok"),
            (nil, nil, "/Users/test/.grok/agent-host-daemon/bin/grok-cli", "cli:grok"),
            (nil, nil, "/opt/homebrew/lib/node_modules/@xai-official/grok/bin/grok", "cli:grok"),
            (nil, nil, "/Users/test/.local/bin/copilot", "cli:copilot"),
            (nil, nil, "/Users/test/.copilot/bin/copilot", "cli:copilot"),
            (nil, nil, "/Users/test/.local/bin/kiro-cli", "cli:kiro"),
            (nil, nil, "/Users/test/.kiro/bin/kiro-cli", "cli:kiro"),
            (nil, nil, "/Users/test/Downloads/kirocli/bin/kiro-cli", "cli:kiro"),
            ("opencode", "5NZ4Q7NXJ4", "/custom/opencode", "cli:opencode"),
            (nil, nil, "/Users/test/.opencode/bin/opencode", "cli:opencode"),
            (nil, nil, "/opt/homebrew/lib/node_modules/@mariozechner/pi-coding-agent/dist/cli.js", "cli:pi"),
            (nil, nil, "/Users/test/.pi/bin/pi", "cli:pi"),
            (nil, nil, "/Users/test/.local/bin/pi-acp", "cli:pi"),
            (nil, nil, "/opt/homebrew/lib/node_modules/pi-acp/index.js", "cli:pi"),
            (nil, nil, "/Users/test/.local/bin/muse", "cli:muse"),
            (nil, nil, "/Users/test/.local/bin/fx", "cli:fx"),
            (nil, nil, "/Users/test/.fx/bin/fx", "cli:fx"),
            (nil, nil, "/Users/test/.local/bin/devin", "cli:devin"),
            (nil, nil, "/Users/test/.local/bin/gemini", "cli:gemini"),
            (nil, nil, "/Users/test/.local/bin/droid", "cli:droid"),
            (nil, nil, "/Users/test/.factory/bin/droid", "cli:droid"),
        ]
        for testCase in cases {
            let matched = AgentCLI.matchIDs(signingID: testCase.signingID, teamID: testCase.teamID, path: testCase.path)
            #expect(matched.contains(testCase.expected), "\(String(describing: testCase)) -> \(matched)")
        }
    }

    /// T3 Code installs ACP Registry agents under ~/.t3/tools/<registry id>/<version>/,
    /// as a binary or with npm or uv. A copy of a CLI Revoke knows is that CLI's too.
    @Test func t3ManagedCopiesBelongToT3CodeAndTheirOwnCLI() {
        let t3 = "com.t3tools.t3code"
        let binaries: [(path: String, cli: String)] = [
            ("/Users/test/.t3/tools/claude-acp/0.120.1/claude-agent-acp", "com.anthropic.claude-code"),
            ("/Users/test/.t3/tools/cursor/2026.12.20/dist-package/cursor-agent", "cli:cursor-agent"),
            ("/Users/test/.t3/tools/devin/1.4.0/bin/devin", "cli:devin"),
            ("/Users/test/.t3/tools/kiro/1.30.2/kirocli/bin/kiro-cli", "cli:kiro"),
            ("/Users/test/.t3/tools/muse-code/2.1.0/muse", "cli:muse"),
            ("/Users/test/.t3/tools/opencode/1.20.4/opencode", "cli:opencode"),
            ("/Users/test/.t3/tools/opencode-v2/1.20.4/opencode", "cli:opencode"),
            ("/Users/test/.t3/tools/antigravity-acp/darwin-arm64/versions/1.6.5/antigravity", "cli:agy"),
        ]
        for binary in binaries {
            #expect(AgentCLI.matchIDs(signingID: nil, teamID: nil, path: binary.path) == [t3, binary.cli], "\(binary.path)")
        }
        let scripts: [(path: String, cli: String)] = [
            ("/Users/test/.t3/tools/codex-acp/2.18.0/npm/lib/node_modules/@agentclientprotocol/codex-acp/dist/index.js", "cli:codex"),
            ("/Users/test/.t3/tools/factory-droid/1.42.0/npm/lib/node_modules/droid/bin/droid.js", "cli:droid"),
            ("/Users/test/.t3/tools/gemini/0.74.1/npm/bin/gemini", "cli:gemini"),
            ("/Users/test/.t3/tools/github-copilot-cli/1.0.129/npm/bin/copilot", "cli:copilot"),
            ("/Users/test/.t3/tools/grok-build/1.0.121/npm/bin/grok", "cli:grok"),
            ("/Users/test/.t3/tools/pi-acp/0.0.36/npm/bin/pi-acp", "cli:pi"),
        ]
        for script in scripts {
            let matched = AgentCLI.matchIDs(signingID: nil, teamID: nil, path: "/opt/homebrew/bin/node",
                                            arguments: ["node", script.path])
            #expect(matched == [t3, script.cli], "\(script.path)")
        }
        // The tunnel, and an agent the registry adds after this was written, are T3 Code's alone.
        for path in ["/Users/test/.t3/tools/cloudflared/2026.12.2/darwin-arm64/cloudflared",
                     "/Users/test/.t3/tools/an-agent-from-next-year/1.0.0/agent"] {
            #expect(AgentCLI.matchIDs(signingID: nil, teamID: nil, path: path) == [t3], "\(path)")
        }
        // A folder that only shares a registry ID's name isn't T3 Code's.
        #expect(AgentCLI.matchIDs(signingID: nil, teamID: nil, path: "/Users/test/tools/gemini/0.74.1/gemini").isEmpty)
        #expect(AgentCLI.matchIDs(signingID: nil, teamID: nil, path: "/Users/test/Dev/cursor/build/server").isEmpty)
    }

    /// Every agent in the ACP Registry as T3 Code 0.1.18 had it cached on 2026-12-27.
    /// Whatever T3 Code installs for one is that CLI's as well as T3 Code's.
    @Test func everyRegistryAgentHasARow() {
        let registry = [
            "amp-acp", "antigravity-acp", "auggie", "autohand", "bob", "claude-acp", "cline", "codebuddy-code",
            "codex-acp", "cortex-code", "corust-agent", "crow-cli", "cursor", "deepagents", "devin", "dimcode", "dirac",
            "factory-droid", "fast-agent", "gemini", "github-copilot-cli", "gitlab-duo", "glm-acp-agent", "goose",
            "grok-build", "harn", "junie", "kilo", "kimchi", "kimi", "kimi-code", "kiro", "minimax-code", "minion-code",
            "mistral-vibe", "muse-code", "nova", "opencode", "opencode-v2", "pi-acp", "poolside", "qoder", "qwen-code",
            "sigit", "stakpak", "vtcode",
        ]
        var rows: Set<String> = []
        for id in registry {
            let matched = AgentCLI.matchIDs(signingID: nil, teamID: nil, path: "/Users/test/.t3/tools/\(id)/1.0.0/agent")
            #expect(matched.contains("com.t3tools.t3code"), "\(id)")
            #expect(matched.count == 2, "\(id): \(matched)")
            rows.formUnion(matched)
        }
        // Every listed CLI is reached this way but `fx`, which the registry doesn't carry.
        #expect(rows.count == AgentCLI.listed.count - 1)
        #expect(!rows.contains("cli:fx"))
    }

    /// Identifiers, teams, and install folders read from each developer's own macOS
    /// release and install script in December 2026, not from documentation.
    @Test func matchesRealReleasesWhereverTheyAreInstalled() {
        let cases: [(signingID: String?, teamID: String?, path: String, expected: String)] = [
            // x.ai's installer: ~/.grok/bin/grok links to the binary in ~/.grok/downloads.
            ("xai-grok-pager", "5Y6N3AJ54S", "/Users/test/.grok/downloads/grok-macos-aarch64", "cli:grok"),
            (nil, nil, "/Users/test/.grok/downloads/grok-macos-aarch64", "cli:grok"),
            ("xai-grok-pager", "5Y6N3AJ54S", "/Users/test/tools/grok", "cli:grok"),
            (nil, nil, "/opt/homebrew/lib/node_modules/@xai-official/grok-darwin-arm64/bin/grok", "cli:grok"),
            // Devin's installer: ~/.local/bin/devin links into ~/.local/share/devin.
            (nil, nil, "/Users/test/.local/share/devin/cli/_versions/3000.18.13/bin/devin", "cli:devin"),
            ("devin", "83Z2LHX6XW", "/Users/test/tools/devin", "cli:devin"),
            // Homebrew's cask and npm's package for Factory's droid.
            ("droid", "SW6TL4V6Q5", "/opt/homebrew/Caskroom/droid/1.41.0/droid", "cli:droid"),
            (nil, nil, "/opt/homebrew/lib/node_modules/@factory/cli-darwin-arm64/bin/droid", "cli:droid"),
            ("copilot", "VEKTX9H2N7", "/Users/test/tools/copilot", "cli:copilot"),
            (nil, nil, "/opt/homebrew/lib/node_modules/@github/copilot-darwin-arm64/copilot", "cli:copilot"),
            ("kiro-cli-chat", "94KV3E626L", "/opt/homebrew/Caskroom/kiro-cli/3.14.0/kirocli/bin/kiro-cli", "cli:kiro"),
            (nil, nil, "/Users/test/.local/bin/kiro-cli-chat", "cli:kiro"),
            ("muse-arm64", "V9WTTPBFK9", "/Users/test/tools/muse", "cli:muse"),
            ("opencode", "5NZ4Q7NXJ4", "/Users/test/.opencode/bin/opencode", "cli:opencode"),
            ("com.anysphere.cursor-agent-worker", "DCNK4UB866",
             "/Users/test/.local/share/cursor-agent/versions/2026.12.29-c9d2c23/cursor-agent-worker-sea", "cli:cursor-agent"),
            ("com.ampcode.amp.cli", "PZT9BJUAA5", "/Users/test/tools/amp", "cli:amp"),
            (nil, nil, "/Users/test/.amp/bin/amp", "cli:amp"),
            ("autohand-macos-arm64", "J59GX2DRN2", "/Users/test/tools/autohand", "cli:autohand"),
            ("cortex", "W4NT6CRQ7U", "/Users/test/tools/cortex", "cli:cortex"),
            ("a.out", "W6RC2CZR58", "/Users/test/tools/duo", "cli:duo"),
            ("harn", "8SXG5TMV2X", "/Users/test/tools/harn", "cli:harn"),
            ("com.intellij.ml.llm.matterhorn.ej.app.cli.standalone", "2ZEFAR8TH3",
             "/Users/test/Applications/junie.app/Contents/MacOS/junie", "cli:junie"),
            ("kimchi", "3RB98S553Y", "/Users/test/tools/kimchi", "cli:kimchi"),
            ("kimi", "2J9472RW75", "/Users/test/tools/kimi", "cli:kimi"),
            ("pool-darwin-arm64", "SDHHA3W3SF", "/Users/test/tools/pool", "cli:poolside"),
            // Block's installer, and Homebrew's formula for the same goose.
            (nil, nil, "/Users/test/.local/bin/goose", "cli:goose"),
            (nil, nil, "/opt/homebrew/Cellar/block-goose-cli/1.64.0/bin/goose", "cli:goose"),
            (nil, nil, "/opt/homebrew/lib/node_modules/@kilocode/cli-darwin-arm64/bin/kilo", "cli:kilo"),
            (nil, nil, "/opt/homebrew/lib/node_modules/@cline/cli-darwin-arm64/cline", "cli:cline"),
            (nil, nil, "/Users/test/.cargo/bin/vtcode", "cli:vtcode"),
            (nil, nil, "/opt/homebrew/bin/stakpak", "cli:stakpak"),
        ]
        for testCase in cases {
            let matched = AgentCLI.matchIDs(signingID: testCase.signingID, teamID: testCase.teamID, path: testCase.path)
            #expect(matched == [testCase.expected], "\(testCase.path) -> \(matched)")
        }
        // Cursor's CLI is Node beside its script, started under the name it was called by.
        let cursor = "/Users/test/.local/share/cursor-agent/versions/2026.12.29-c9d2c23"
        #expect(AgentCLI.matchIDs(signingID: "node", teamID: "HX7739G8FX", path: cursor + "/node",
                                  arguments: ["/Users/test/.local/bin/cursor-agent", "--disable-sigusr1", "--use-system-ca",
                                              cursor + "/index.js", "acp"]) == ["cli:cursor-agent"])
        // npm's commands are scripts Node runs by the name in the bin folder.
        for (command, cli) in [("auggie", "cli:auggie"), ("cline", "cli:cline"), ("codebuddy", "cli:codebuddy"),
                               ("qwen", "cli:qwen"), ("qodercli", "cli:qoder"), ("kilocode", "cli:kilo"),
                               ("dimcode", "cli:dimcode"), ("sigit", "cli:sigit"), ("kimi", "cli:kimi")] {
            #expect(AgentCLI.matchIDs(signingID: nil, teamID: nil, path: "/opt/homebrew/bin/node",
                                      arguments: ["node", "/opt/homebrew/bin/\(command)"]) == [cli], "\(command)")
        }
        // uv and pipx name the tool in the interpreter's own path, the first argument.
        #expect(AgentCLI.matchIDs(
            signingID: nil, teamID: nil, path: "/Users/test/.local/share/uv/python/cpython-3.13.1-macos-aarch64-none/bin/python3.13",
            arguments: ["/Users/test/.local/share/uv/tools/mistral-vibe/bin/python", "/Users/test/.local/bin/vibe"]) == ["cli:vibe"])
        #expect(AgentCLI.matchIDs(
            signingID: nil, teamID: nil, path: "/opt/homebrew/Cellar/python@3.13/3.13.1/Frameworks/Python.framework/Versions/3.13/bin/python3.13",
            arguments: ["/Users/test/.local/pipx/venvs/kimi-cli/bin/python", "/Users/test/.local/bin/kimi"]) == ["cli:kimi"])
        #expect(AgentCLI.matchIDs(
            signingID: nil, teamID: nil, path: "/Users/test/.local/share/uv/python/cpython-3.13.1-macos-aarch64-none/bin/python3.13",
            arguments: ["/Users/test/.local/share/uv/tools/ruff/bin/python", "/Users/test/.local/bin/ruff"]).isEmpty)
    }

    /// An editor's remote tunnel, run by launchd with the editor closed, is the editor.
    /// Kiro CLI's programs are Kiro CLI whether its installer or its app holds them.
    @Test func backgroundServicesInsideAppsBelongToTheirRows() {
        let tunnels: [(signingID: String, teamID: String, path: String, expected: String)] = [
            ("code-tunnel", "UBF8T346G9", "/Applications/Visual Studio Code.app/Contents/Resources/app/bin/code-tunnel", "com.microsoft.VSCode"),
            ("code-tunnel-insiders", "UBF8T346G9",
             "/Applications/Visual Studio Code - Insiders.app/Contents/Resources/app/bin/code-tunnel-insiders", "com.microsoft.VSCodeInsiders"),
            ("codium-tunnel", "VC39D2VNQ7", "/Applications/VSCodium.app/Contents/Resources/app/bin/codium-tunnel", "com.vscodium"),
            ("cursor-tunnel", "VDXQ22DGB9", "/Applications/Cursor.app/Contents/Resources/app/bin/cursor-tunnel", "com.todesktop.230313mzl4w4u92"),
            ("void-tunnel", "ZUZ6WG9BCN", "/Applications/Void.app/Contents/Resources/app/bin/void-tunnel", "com.void"),
            ("kiro-cli-chat", "94KV3E626L", "/Applications/Kiro CLI.app/Contents/MacOS/kiro-cli-chat", "cli:kiro"),
            ("kiro-cli", "94KV3E626L", "/Applications/Kiro CLI.app/Contents/MacOS/kiro-cli", "cli:kiro"),
            ("kiro-cli-term", "94KV3E626L", "/Applications/Kiro CLI.app/Contents/MacOS/kiro-cli-term", "cli:kiro"),
        ]
        for tunnel in tunnels {
            #expect(AgentCLI.matchIDs(signingID: tunnel.signingID, teamID: tunnel.teamID, path: tunnel.path) == [tunnel.expected],
                    "\(tunnel.path)")
        }
        // Another developer's program of the same name isn't.
        #expect(AgentCLI.matchIDs(signingID: "code-tunnel", teamID: "OTHERTEAM1", path: "/Users/test/bin/code-tunnel").isEmpty)
        // The watched apps these belong to.
        for id in ["com.void", "com.voideditor.Void", "com.amazon.codewhisperer", "com.amazon.inputmethod.codewhisperer"] {
            #expect(Client.bundle(id).vendor.map(Client.watchedVendors.contains) == true, "\(id)")
        }
        #expect(Client.bundle("com.amazon.inputmethod.codewhisperer").vendor == Client.bundle("com.amazon.codewhisperer").vendor)
        #expect(Client.bundle("com.amazon.Kindle").vendor.map(Client.watchedVendors.contains) == false)
    }

    /// Names other tools already have aren't taken for agents.
    @Test func leavesSameNamedToolsAlone() {
        for path in [
            "/opt/homebrew/bin/amp",                       // Homebrew's amp is a text editor.
            "/opt/homebrew/Cellar/amp/0.7.1/bin/amp",
            "/opt/homebrew/bin/goose",                     // Homebrew's goose runs database migrations.
            "/opt/homebrew/Cellar/goose/3.26.0/bin/goose",
            "/opt/homebrew/bin/cortex", "/usr/local/bin/duo", "/opt/homebrew/bin/pool", "/opt/homebrew/bin/nova",
            "/opt/homebrew/bin/harn", "/Users/test/.local/bin/vibe", "/Users/test/.local/bin/kilo",
        ] {
            #expect(AgentCLI.matchIDs(signingID: nil, teamID: nil, path: path).isEmpty, "\(path)")
        }
        // A React Native project's own `bob`, and scripts called dirac, nova, or dim.
        for script in ["/Users/test/proj/node_modules/.bin/bob", "/opt/homebrew/bin/dirac", "/opt/homebrew/bin/nova",
                       "/opt/homebrew/bin/dim", "/opt/homebrew/bin/code-acp", "/opt/homebrew/bin/compass"] {
            #expect(AgentCLI.matchIDs(signingID: nil, teamID: nil, path: "/opt/homebrew/bin/node",
                                      arguments: ["node", script]).isEmpty, "\(script)")
        }
        // Run from its package, the same Bob is IBM's.
        #expect(AgentCLI.matchIDs(signingID: nil, teamID: nil, path: "/opt/homebrew/bin/node",
                                  arguments: ["node", "/opt/homebrew/lib/node_modules/@ibm/bob/dist/cli.js"]) == ["cli:bob"])
        // A signature only counts with its developer's team, and a CLI inside an app is the app's:
        // Devin Desktop and VS Code each bundle one.
        #expect(AgentCLI.matchIDs(signingID: "a.out", teamID: nil, path: "/Users/test/tools/duo").isEmpty)
        #expect(AgentCLI.matchIDs(signingID: "kimi", teamID: "OTHERTEAM1", path: "/Users/test/tools/thing").isEmpty)
        #expect(AgentCLI.matchIDs(signingID: "devin", teamID: "83Z2LHX6XW",
                                  path: "/Applications/Devin.app/Contents/Resources/app/bin/devin").isEmpty)
        #expect(AgentCLI.matchIDs(signingID: "copilot", teamID: "UBF8T346G9",
                                  path: "/Applications/Visual Studio Code.app/Contents/Resources/app/bin/copilot").isEmpty)
    }

    /// T3 Code's background service: launchd runs ~/.t3/runtime/launcher/t3, which runs
    /// the pinned runtime's `t3 serve`. An update hands over through a one-shot job
    /// that is a shell with the runtime's files among its arguments.
    @Test func t3BackgroundServiceIsT3Code() {
        let t3: Set<String> = ["com.t3tools.t3code"]
        #expect(AgentCLI.matchIDs(signingID: nil, teamID: nil, path: "/Users/test/.t3/runtime/launcher/t3",
                                  arguments: ["/Users/test/.t3/runtime/launcher/t3", "__service-launcher"]) == t3)
        #expect(AgentCLI.matchIDs(signingID: nil, teamID: nil, path: "/Users/test/.t3/runtime/versions/0.1.18/t3",
                                  arguments: ["/Users/test/.t3/runtime/versions/0.1.18/t3", "serve"]) == t3)
        #expect(AgentCLI.matchIDs(
            signingID: "com.apple.sh", teamID: nil, path: "/bin/sh",
            arguments: ["/bin/sh", "-c", "plist=$1\ntarget=$2\nshift 2\n\"$@\"\nrm -f \"$plist\"\nlaunchctl bootout \"$target\" >/dev/null 2>&1",
                        "_", "/Users/test/.t3/runtime/.handoff-1a2b3c4d.plist",
                        "gui/501/com.t3tools.t3code.service.handoff.1a2b3c4d",
                        "/Users/test/.t3/runtime/versions/0.1.18/t3", "service", "install"]) == t3)
        // Signed by T3 Tools, it's T3 Code with its data folder moved (T3CODE_HOME), too.
        #expect(AgentCLI.matchIDs(signingID: "t3", teamID: "ARK85ZXQ4Z", path: "/Volumes/Work/t3-data/runtime/versions/0.1.18/t3",
                                  arguments: ["/Volumes/Work/t3-data/runtime/versions/0.1.18/t3", "serve"]) == t3)
        #expect(AgentCLI.matchIDs(signingID: "t3", teamID: "OTHERTEAM1", path: "/Users/test/bin/t3").isEmpty)
        // The same shell running something else isn't.
        #expect(AgentCLI.matchIDs(signingID: "com.apple.sh", teamID: nil, path: "/bin/sh",
                                  arguments: ["/bin/sh", "-c", "sleep 5 >/dev/null", "_", "/Users/test/notes.txt"]).isEmpty)
    }

    @Test func matchesInterpretedCLIScriptsAndRejectsFlags() {
        #expect(AgentCLI.isInterpreter(executablePath: "/opt/homebrew/bin/node"))
        #expect(AgentCLI.isInterpreter(executablePath: "/usr/bin/python3"))
        #expect(AgentCLI.isInterpreter(executablePath: "/bin/sh"))
        #expect(!AgentCLI.isInterpreter(executablePath: "/Users/test/.local/bin/agy"))

        #expect(AgentCLI.matchIDs(
            signingID: nil, teamID: nil, path: "/opt/homebrew/bin/node",
            arguments: ["node", "/opt/homebrew/bin/copilot"]
        ) == ["cli:copilot"])
        #expect(AgentCLI.matchIDs(
            signingID: nil, teamID: nil, path: "/opt/homebrew/bin/node",
            arguments: ["node", "/Users/test/node_modules/.bin/pi"]
        ) == ["cli:pi"])
        #expect(AgentCLI.matchIDs(
            signingID: nil, teamID: nil, path: "/opt/homebrew/bin/node",
            arguments: ["node", "/opt/homebrew/lib/node_modules/@openai/codex/bin/codex.js"]
        ) == ["cli:codex"])
        #expect(AgentCLI.matchIDs(
            signingID: nil, teamID: nil, path: "/opt/homebrew/bin/node",
            arguments: ["node", "--require", "/Applications/T3 Code (Beta).app/Contents/Resources/app.asar/apps/desktop/dist-electron/compileCache.cjs",
                        "/Applications/T3 Code (Beta).app/Contents/Resources/app.asar/apps/server/dist/bin.mjs"]
        ) == ["com.t3tools.t3code"])
        #expect(AgentCLI.matchIDs(
            signingID: nil, teamID: nil, path: "/opt/homebrew/bin/node",
            arguments: ["node", "/Users/test/app.js", "--agent=codex", "claude"]
        ).isEmpty)
        #expect(AgentCLI.matchIDs(
            signingID: nil, teamID: nil, path: "/opt/homebrew/bin/node",
            arguments: ["node", "--require", "/opt/homebrew/bin/codex", "/Users/test/app.js"]
        ).isEmpty)
    }

    @Test func aShellCommandThatMentionsACLIsFolderIsNotThatCLI() {
        // The text after -c is a command, not a script: reading Codex's settings doesn't
        // make the shell Codex.
        for flag in ["-c", "-lc", "-ilc"] {
            for shell in ["/bin/sh", "/bin/bash", "/bin/zsh"] {
                #expect(AgentCLI.matchIDs(
                    signingID: nil, teamID: nil, path: shell,
                    arguments: [shell, flag, "cat /Users/test/.codex/config.toml | grep /Users/test/.gemini/"]
                ).isEmpty, "\(shell) \(flag)")
            }
        }
        // A script handed to the shell is still what it runs, with or without options.
        #expect(AgentCLI.matchIDs(signingID: nil, teamID: nil, path: "/bin/sh",
                                  arguments: ["/bin/sh", "/Users/test/.local/bin/copilot", "192.168.64.1"]) == ["cli:copilot"])
        #expect(AgentCLI.matchIDs(signingID: nil, teamID: nil, path: "/bin/zsh",
                                  arguments: ["/bin/zsh", "-e", "/Users/test/.codex/bin/wrapper.sh"]) == ["cli:codex"])
        // So are the arguments a -c command is given after its text.
        #expect(AgentCLI.matchIDs(signingID: nil, teamID: nil, path: "/bin/sh",
                                  arguments: ["/bin/sh", "-c", "exec \"$@\"", "_", "/Users/test/.local/bin/gemini"]) == ["cli:gemini"])
        // Only shells take -c that way: node's -c checks a script's syntax.
        #expect(AgentCLI.matchIDs(signingID: nil, teamID: nil, path: "/opt/homebrew/bin/node",
                                  arguments: ["node", "-c", "/opt/homebrew/lib/node_modules/@openai/codex/bin/codex.js"]) == ["cli:codex"])
    }

    @Test func rejectsUnrelatedToolsAndAppBundledGenericIDs() {
        // Homebrew's JSON viewer `fx` is not Vercel's `fx` CLI.
        #expect(AgentCLI.matchIDs(signingID: nil, teamID: nil, path: "/opt/homebrew/Cellar/fx/35.0.0/bin/fx").isEmpty)
        #expect(AgentCLI.canonicalKey(forPath: "/opt/homebrew/Cellar/fx/35.0.0/bin/fx") == nil)
        // Unrelated `pi` binary should not match.
        #expect(AgentCLI.matchIDs(signingID: nil, teamID: nil, path: "/opt/homebrew/bin/pi").isEmpty)
        #expect(AgentCLI.matchIDs(signingID: nil, teamID: nil, path: "/Users/test/.local/bin/pi").isEmpty)
        // Cursor.app's internal grok-build shim is inside Cursor.app, not a standalone CLI.
        #expect(AgentCLI.matchIDs(signingID: nil, teamID: nil, path: "/Applications/Cursor.app/Contents/Resources/app/bin/grok-build").isEmpty)
        // Antigravity.app's executable is a desktop app bundle, not the standalone `antigravity` CLI.
        #expect(AgentCLI.matchIDs(signingID: nil, teamID: nil, path: "/Applications/Antigravity.app/Contents/MacOS/antigravity").isEmpty)
        // Generic `cli` signing ID inside an app bundle or from another team must not match Antigravity CLI.
        #expect(AgentCLI.matchIDs(signingID: "cli", teamID: "EQHXZ8M8AV", path: "/Applications/Some.app/Contents/MacOS/cli").isEmpty)
        #expect(AgentCLI.matchIDs(signingID: "cli", teamID: "OTHERTEAM1", path: "/Users/test/.local/bin/tool").isEmpty)
        // Unrelated tools.
        #expect(AgentCLI.matchIDs(signingID: "com.apple.curl", teamID: nil, path: "/usr/bin/curl").isEmpty)
        #expect(AgentCLI.matchIDs(signingID: nil, teamID: nil, path: "/usr/local/bin/curl").isEmpty)
        #expect(AgentCLI.canonicalKey(forPath: "/Users/test/.local/bin/codex") == "cli:codex")
    }

    @Test func parsesProcArgs2BuffersAndRejectsMalformedData() {
        var buffer = Data()
        var argc: Int32 = 3
        withUnsafeBytes(of: &argc) { buffer.append(contentsOf: $0) }
        buffer.append(contentsOf: "/opt/homebrew/bin/node\0\0\0".utf8)
        buffer.append(contentsOf: "node\0--flag\0/opt/homebrew/bin/copilot\0".utf8)
        #expect(AgentCLI.parseProcArgs2(buffer) == ["node", "--flag", "/opt/homebrew/bin/copilot"])
        #expect(AgentCLI.parseProcArgs2(buffer, maxArgs: 2) == ["node", "--flag"])

        // Truncated or empty buffers return empty without trapping.
        #expect(AgentCLI.parseProcArgs2(Data()).isEmpty)
        #expect(AgentCLI.parseProcArgs2(Data([1, 2])).isEmpty)
        var zeroArgc: Int32 = 0
        var empty = Data()
        withUnsafeBytes(of: &zeroArgc) { empty.append(contentsOf: $0) }
        #expect(AgentCLI.parseProcArgs2(empty).isEmpty)
        #expect(AgentCLI.parseProcArgs2(Data(repeating: 0x41, count: 16)).isEmpty)
    }

    @Test func findsInstalledCLIsStrictlyAndRejectsForeignSymlinks() throws {
        let fm = FileManager.default
        let home = fm.temporaryDirectory.appendingPathComponent("revoke-cli-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: home) }

        func makeExecutable(_ relative: String) throws -> URL {
            let url = home.appendingPathComponent(relative)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("#!/bin/sh\n".utf8).write(to: url)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
            return url
        }

        _ = try makeExecutable(".local/bin/agy")
        let codexTarget = try makeExecutable(".codex/packages/standalone/current/bin/codex")
        try fm.createSymbolicLink(at: home.appendingPathComponent(".local/bin/codex"), withDestinationURL: codexTarget)
        let claudeTarget = try makeExecutable(".local/share/claude/versions/2.1.358")
        try fm.createSymbolicLink(at: home.appendingPathComponent(".local/bin/claude"), withDestinationURL: claudeTarget)
        _ = try makeExecutable(".t3/bin/t3")
        let foreignFX = try makeExecutable("homebrew/Cellar/fx/35.0.0/bin/fx")
        try fm.createSymbolicLink(at: home.appendingPathComponent(".local/bin/fx"), withDestinationURL: foreignFX)
        _ = try makeExecutable(".local/bin/pi")

        #expect(AgentCLI.installedPath(for: "cli:agy", home: home.path) == home.appendingPathComponent(".local/bin/agy").path)
        #expect(AgentCLI.installedPath(for: "cli:codex", home: home.path) == home.appendingPathComponent(".local/bin/codex").path)
        #expect(AgentCLI.installedPath(for: "com.anthropic.claude-code", home: home.path) == home.appendingPathComponent(".local/bin/claude").path)
        #expect(AgentCLI.installedPath(for: "com.t3tools.t3code", home: home.path) == home.appendingPathComponent(".t3/bin/t3").path)
        // Symlinked Homebrew `fx` and bare `~/.local/bin/pi` do not match.
        #expect(AgentCLI.installedPath(for: "cli:fx", home: home.path) == nil)
        #expect(AgentCLI.installedPath(for: "cli:pi", home: home.path) == nil)
        // Replacing fx with a real ~/.local/bin/fx binary matches.
        try fm.removeItem(at: home.appendingPathComponent(".local/bin/fx"))
        _ = try makeExecutable(".local/bin/fx")
        #expect(AgentCLI.installedPath(for: "cli:fx", home: home.path) == home.appendingPathComponent(".local/bin/fx").path)
    }
}

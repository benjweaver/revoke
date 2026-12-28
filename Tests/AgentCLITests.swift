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
        #expect(Set(ids) == expected)
        #expect(AgentCLI.byID["com.t3tools.t3code"]?.isBundleBacked == true)
        #expect(AgentCLI.byID["com.anthropic.claude-code"]?.isBundleBacked == true)
        #expect(AgentCLI.standaloneIDs.count == 13)
        #expect(AgentCLI.standaloneIDs.allSatisfy { $0.hasPrefix(AgentCLI.prefix) })
    }

    @Test func matchesEveryCLIBySigningOrPath() {
        let cases: [(signingID: String?, teamID: String?, path: String?, expected: String)] = [
            (nil, nil, "/Users/test/.t3/bin/t3", "com.t3tools.t3code"),
            (nil, nil, "/Users/test/.t3/runtime/versions/0.1.18/t3", "com.t3tools.t3code"),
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

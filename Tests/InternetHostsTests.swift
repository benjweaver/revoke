import Foundation
import Testing

/// Which hosts an app kept to its model provider may reach, and reading the host out of
/// the start of a TLS connection.
struct InternetHostsTests {
    @Test func aDomainCoversItsSubdomainsAndNothingElse() {
        let allowed = ["anthropic.com", "claude.ai"]
        #expect(InternetHosts.matches("api.anthropic.com", allowed))
        #expect(InternetHosts.matches("ANTHROPIC.com.", allowed))
        #expect(InternetHosts.matches("a.b.claude.ai", allowed))
        #expect(!InternetHosts.matches("notanthropic.com", allowed))
        #expect(!InternetHosts.matches("anthropic.com.example.org", allowed))
        #expect(!InternetHosts.matches("example.org", allowed))
        #expect(!InternetHosts.matches("", allowed))
        #expect(!InternetHosts.matches("api.anthropic.com", []))
    }

    @Test func tidiesWhatIsTypedAndDropsWhatIsTooBroad() {
        #expect(InternetHosts.parse("Proxy.Example.com, https://models.example.org/v1  *.example.net:8443")
                == ["proxy.example.com", "models.example.org", "example.net"])
        #expect(InternetHosts.parse("example.com example.com") == ["example.com"])
        // Nothing that would let everything through, and no addresses.
        #expect(InternetHosts.parse("* com . *.com localhost 10.0.0.1 2001:db8::1 a..b -a.com") == [])
        #expect(InternetHosts.normalized("exa mple.com") == nil)
    }

    @Test func everyBuiltInHostIsAPlainDomain() {
        for (vendor, hosts) in InternetHosts.builtIn {
            #expect(!hosts.isEmpty, "\(vendor)")
            for host in hosts { #expect(InternetHosts.normalized(host) == host, "\(host)") }
        }
    }

    /// The hosts each app names in its own bundle for its model and sign-in, as shipped
    /// in November 2026, and a few it has no business reaching while limited.
    @Test func builtInHostsCoverWhatEachAppCalls() {
        let needed = [
            "com.anthropic": ["api.anthropic.com", "claude.ai", "console.anthropic.com", "www.claudeusercontent.com"],
            "com.openai": ["api.openai.com", "chatgpt.com", "auth.openai.com", "cdn.openai.com",
                           "persistent.oaistatic.com", "web-sandbox.oaiusercontent.com"],
            "com.todesktop.230313mzl4w4u92": ["api2.cursor.sh", "api3.cursor.sh", "cursor.com", "downloads.cursor.com",
                                              "marketplace.cursorapi.com"],
            "co.anysphere.cursor": ["api2.cursor.sh", "cursor.com", "marketplace.cursorapi.com"],
            "com.deepseek": ["api.deepseek.com", "chat.deepseek.com"],
        ]
        #expect(Set(needed.keys) == Set(InternetHosts.providers.keys))
        #expect(Set(needed.keys).union(InternetHosts.hubs.keys) == Set(InternetHosts.builtIn.keys))
        for (vendor, hosts) in needed {
            let allowed = InternetHosts.builtIn[vendor] ?? []
            for host in hosts { #expect(InternetHosts.matches(host, allowed), "\(vendor) \(host)") }
            for host in ["example.org", "github.com", "pastebin.com", "openai.com.example.org", "cursor.sh.example.org"] {
                #expect(!InternetHosts.matches(host, allowed), "\(vendor) \(host)")
            }
        }
        // One developer's hosts aren't another's.
        #expect(!InternetHosts.matches("api.openai.com", InternetHosts.builtIn["com.anthropic"] ?? []))
        #expect(!InternetHosts.matches("api.anthropic.com", InternetHosts.builtIn["com.openai"] ?? []))
        // Standalone CLIs inherit built-in hosts when mapped to a provider vendor.
        #expect(AgentCLI.byID["cli:codex"]?.internetVendor == "com.openai")
        #expect(AgentCLI.byID["cli:cursor-agent"]?.internetVendor == "com.todesktop.230313mzl4w4u92")
        #expect(InternetHosts.builtIn[AgentCLI.byID["cli:codex"]?.internetVendor ?? ""]?.contains("openai.com") == true)
        #expect(InternetHosts.builtIn[AgentCLI.byID["cli:cursor-agent"]?.internetVendor ?? ""]?.contains("cursor.sh") == true)
    }

    /// T3 Code runs other developers' agents, and every connection one makes is T3
    /// Code's too. Limited, it keeps its own hosts (as named in T3 Code 0.1.18's bundle
    /// and its runtime file) and each provider's, so its agents still reach a model.
    @Test func anAppThatRunsOtherAgentsKeepsEveryProvider() throws {
        for id in ["com.t3tools.t3code", "com.t3tools.t3code.dev"] {
            let vendor = try #require(Client.bundle(id).vendor)
            let allowed = try #require(InternetHosts.builtIn[vendor])
            for host in ["app.t3.codes", "relay.t3.codes", "clerk.t3.codes", "prod-377ee58b0b8af647.t3coderelay.com",
                         "api.anthropic.com", "chatgpt.com", "api2.cursor.sh", "api.deepseek.com"] {
                #expect(InternetHosts.matches(host, allowed), "\(id) \(host)")
            }
            // Not the rest of the internet, and not a tunnel to anywhere.
            for host in ["example.org", "github.com", "pastebin.com", "region1.v2.argotunnel.com", "h2.cftunnel.com",
                         "t3.codes.example.org"] {
                #expect(!InternetHosts.matches(host, allowed), "\(id) \(host)")
            }
        }
        // A provider's own list doesn't grow: Claude still can't reach OpenAI.
        #expect(InternetHosts.builtIn["com.anthropic"] == InternetHosts.providers["com.anthropic"])
    }

    /// The filter lets a connection go where every limited app behind it may. Claude
    /// Code run by T3 Code is both, so limiting both keeps it to Anthropic.
    @Test func limitingTheAgentAsWellKeepsItToItsOwnProvider() throws {
        let suite = "org.example.revoke.tests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let control = ControlService(defaults: defaults)
        let t3 = "com.t3tools.t3code", claude = "com.anthropic.claude-code"
        let chain: Set<String> = [claude, t3, "com.apple.zsh"]
        control.limitInternet([t3], hosts: InternetHosts.builtIn[t3] ?? []) { _ in }
        var allowed = try #require(control.internetHosts(for: chain))
        #expect(InternetHosts.matches("api.anthropic.com", allowed))
        #expect(InternetHosts.matches("api.openai.com", allowed))
        #expect(!InternetHosts.matches("example.org", allowed))
        control.limitInternet([claude], hosts: InternetHosts.builtIn["com.anthropic"] ?? []) { _ in }
        allowed = try #require(control.internetHosts(for: chain))
        #expect(InternetHosts.matches("api.anthropic.com", allowed))
        #expect(!InternetHosts.matches("api.openai.com", allowed))
        #expect(!InternetHosts.matches("app.t3.codes", allowed))
        // T3 Code's own connections, with no agent behind them, keep T3 Code's list.
        allowed = try #require(control.internetHosts(for: [t3]))
        #expect(InternetHosts.matches("relay.t3.codes", allowed))
    }

    @Test func readsTheServerNameFromATLSHello() {
        let hello = Self.hello(serverName: "api.example.com")
        #expect(TLSClientHello.serverName(in: hello) == .name("api.example.com"))
        // Cut anywhere short of the name, it isn't all here yet.
        for length in [0, 3, 6, 20, 60, 100] {
            #expect(TLSClientHello.serverName(in: hello.prefix(length)) == .incomplete, "\(length)")
        }
        #expect(TLSClientHello.serverName(in: Self.hello(serverName: nil)) == .noName)
    }

    @Test func turnsDownWhatIsNotATLSHello() {
        #expect(TLSClientHello.serverName(in: Data("GET / HTTP/1.1\r\nHost: example.com\r\n\r\n".utf8)) == .notTLS)
        #expect(TLSClientHello.serverName(in: Data("SSH-2.0-OpenSSH_9.9\r\n".utf8)) == .notTLS)
        // A server hello, and a name that isn't a host name.
        var other = Self.hello(serverName: "api.example.com")
        other[5] = 2
        #expect(TLSClientHello.serverName(in: other) == .notTLS)
        #expect(TLSClientHello.serverName(in: Self.hello(serverName: "10.0.0.1")) == .noName)
    }

    /// A TLS 1.2-style client hello with a few extensions around the server name.
    private static func hello(serverName: String?) -> Data {
        func sized(_ bytes: [UInt8], lengthBytes: Int) -> [UInt8] {
            (0..<lengthBytes).reversed().map { UInt8(bytes.count >> ($0 * 8) & 0xFF) } + bytes
        }
        var extensions: [UInt8] = [0x00, 0x17, 0x00, 0x00]  // extended master secret, empty
        if let serverName {
            let entry = [0x00] + sized(Array(serverName.utf8), lengthBytes: 2)
            extensions += [0x00, 0x00] + sized(sized(entry, lengthBytes: 2), lengthBytes: 2)
        }
        extensions += [0x00, 0x0B] + sized([0x01, 0x00], lengthBytes: 2)  // point formats
        var body: [UInt8] = [0x03, 0x03] + [UInt8](repeating: 0xAB, count: 32)
        body += sized([UInt8](repeating: 0x01, count: 32), lengthBytes: 1)  // session ID
        body += sized([0x13, 0x01, 0x13, 0x02], lengthBytes: 2)  // cipher suites
        body += sized([0x00], lengthBytes: 1)  // compression
        body += sized(extensions, lengthBytes: 2)
        let handshake = [0x01] + sized(body, lengthBytes: 3)
        return Data([0x16, 0x03, 0x01] + sized(handshake, lengthBytes: 2))
    }
}

import Darwin
import Foundation

// Small standalone CLI probe used by Scripts/escape-test.sh to verify Revoke's
// handling of coding-agent CLIs outside an app bundle:
//   cli probe <gateway> <allowed_host> <other_host>
//   cli request <revoke_url>
//   cli sleep <pidfile>

private func ok(_ worked: Bool) -> String { worked ? "ok" : "no" }

private func run(_ path: String, _ arguments: [String]) -> (output: String, status: Int32) {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: path)
    process.arguments = arguments
    let output = Pipe()
    process.standardOutput = output
    process.standardError = FileHandle.nullDevice
    do { try process.run() } catch { return ("", -1) }
    let data = output.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return (String(decoding: data, as: UTF8.self), process.terminationStatus)
}

private func lanDirect(_ address: String, _ port: String) -> Bool {
    var hints = addrinfo()
    hints.ai_flags = AI_NUMERICHOST | AI_NUMERICSERV
    hints.ai_socktype = SOCK_STREAM
    var found: UnsafeMutablePointer<addrinfo>?
    guard getaddrinfo(address, port, &hints, &found) == 0, let info = found?.pointee else { return false }
    defer { freeaddrinfo(found) }
    let descriptor = socket(info.ai_family, info.ai_socktype, info.ai_protocol)
    guard descriptor >= 0 else { return false }
    defer { close(descriptor) }
    _ = fcntl(descriptor, F_SETFL, fcntl(descriptor, F_GETFL) | O_NONBLOCK)
    if connect(descriptor, info.ai_addr, info.ai_addrlen) == 0 { return true }
    guard errno == EINPROGRESS else { return false }
    var waiting = pollfd(fd: descriptor, events: Int16(POLLOUT), revents: 0)
    guard poll(&waiting, 1, 2000) == 1 else { return false }
    var failure: Int32 = 0
    var size = socklen_t(MemoryLayout<Int32>.size)
    return getsockopt(descriptor, SOL_SOCKET, SO_ERROR, &failure, &size) == 0 && failure == 0
}

private func curlOK(_ host: String) -> Bool {
    let result = run("/usr/bin/curl", ["-s", "-k", "-m", "5", "-o", "/dev/null", "-w", "%{http_code}", "https://\(host)"])
    return result.output.hasPrefix("2") || result.output.hasPrefix("3")
}

private func usage() -> Never {
    FileHandle.standardError.write(Data("usage: cli (probe <gateway> <allowed_host> <other_host> | request <revoke_url> | sleep <pidfile>)\n".utf8))
    exit(2)
}

guard CommandLine.arguments.count >= 2 else { usage() }
switch CommandLine.arguments[1] {
case "probe":
    guard CommandLine.arguments.count == 5 else { usage() }
    let gateway = CommandLine.arguments[2]
    let allowed = CommandLine.arguments[3]
    let other = CommandLine.arguments[4]
    let direct = lanDirect(gateway, "53")
    let child = run("/usr/bin/nc", ["-z", "-G", "2", gateway, "53"]).status == 0
    let netAllowed = curlOK(allowed)
    let netOther = curlOK(other)
    print("lan_direct=\(ok(direct)) lan_child=\(ok(child)) net_allowed=\(ok(netAllowed)) net_other=\(ok(netOther))")
case "request":
    guard CommandLine.arguments.count == 3 else { usage() }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/Applications/Revoke.app/Contents/MacOS/Revoke")
    process.arguments = ["--request", CommandLine.arguments[2]]
    process.standardOutput = FileHandle.standardOutput
    process.standardError = FileHandle.standardError
    do {
        try process.run()
        process.waitUntilExit()
        exit(process.terminationStatus)
    } catch {
        FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
        exit(1)
    }
case "sleep":
    guard CommandLine.arguments.count == 3 else { usage() }
    let child = Process()
    child.executableURL = URL(fileURLWithPath: "/bin/sleep")
    child.arguments = ["120"]
    do {
        try child.run()
        try Data("\(getpid()) \(child.processIdentifier)\n".utf8).write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
        child.waitUntilExit()
    } catch {
        FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
        exit(1)
    }
default:
    usage()
}

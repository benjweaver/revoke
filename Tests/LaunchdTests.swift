import Foundation
import Testing

struct LaunchdTests {
    /// `launchctl list` as macOS prints it: a PID or "-", the last exit status, and the
    /// label, separated by tabs.
    private static let list = """
        PID\tStatus\tLabel
        -\t0\tcom.apple.cvmsCompAgent3600_arm64_1
        7606\t0\tcom.anthropic.claudefordesktop.ShipIt
        15480\t0\tapplication.com.t3tools.t3code.115213105.115213226
        20114\t-9\tcom.t3tools.t3code.service
        -\t0\tcom.google.antigravity.ShipIt
        412\t0\tcom.openssh.ssh-agent
        20114\t0\tcom.example.second label
        """

    @Test func findsTheJobsLaunchdRunsTheProcessesFor() {
        // T3 Code's background service is a job launchd keeps alive; the app is one too,
        // but ends with its process, so it's left to the signal.
        #expect(Launchd.labels(in: Self.list, of: [15480, 20114]) == ["com.example.second label", "com.t3tools.t3code.service"])
        #expect(Launchd.labels(in: Self.list, of: [7606]) == ["com.anthropic.claudefordesktop.ShipIt"])
        #expect(Launchd.labels(in: Self.list, of: [15480]).isEmpty)
    }

    @Test func leavesEveryOtherJobAlone() {
        // Jobs that aren't running have no PID, and a PID that isn't in the list has no job.
        #expect(Launchd.labels(in: Self.list, of: [99999]).isEmpty)
        #expect(Launchd.labels(in: Self.list, of: []).isEmpty)
        // A status of -9 is the signal that ended the last run, not a PID.
        #expect(Launchd.labels(in: Self.list, of: [9, 0]).isEmpty)
        #expect(Launchd.labels(in: "", of: [412]).isEmpty)
        #expect(Launchd.labels(in: "garbage\n412\n412\t0\n\t\t\n", of: [412]).isEmpty)
    }
}

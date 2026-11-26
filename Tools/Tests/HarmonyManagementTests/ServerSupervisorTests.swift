import Foundation
import HarmonyManagement
import Testing

@Suite("Pid file and server state")
struct ServerSupervisorTests {
  private func policy() -> StopPolicy {
    var policy = StopPolicy()
    policy.gracePeriod = .milliseconds(100)
    policy.killTimeout = .milliseconds(100)
    policy.pollInterval = .milliseconds(10)
    policy.announceAfter = .milliseconds(30)
    return policy
  }

  private func supervisor(
    _ directory: URL, control: FakeProcessControl, console: Console = .silent
  ) -> (ServerSupervisor, HarmonyDirectories) {
    let directories = HarmonyDirectories(root: directory)
    let supervisor = ServerSupervisor(
      directories: directories,
      executable: directory.appending(path: "harmonyd"),
      control: control,
      console: console,
      policy: policy()
    )
    return (supervisor, directories)
  }

  @Test func pidFileRoundTrip() async throws {
    try await withTemporaryDirectory { directory in
      let file = PidFile(url: directory.appending(path: "run/harmonyd.pid"))
      #expect(try file.read() == nil)
      try file.write(4242)
      #expect(try file.read() == 4242)
      try file.remove()
      #expect(try file.read() == nil)
    }
  }

  @Test func unreadablePidFileIsIgnored() async throws {
    try await withTemporaryDirectory { directory in
      let url = directory.appending(path: "p.pid")
      try "garbage".write(to: url, atomically: true, encoding: .utf8)
      #expect(try PidFile(url: url).read() == nil)
      try "-5".write(to: url, atomically: true, encoding: .utf8)
      #expect(try PidFile(url: url).read() == nil)
    }
  }

  @Test func stateFollowsPidFileAndProcessTable() async throws {
    try await withTemporaryDirectory { directory in
      let control = FakeProcessControl(alive: [10], names: [10: "harmonyd", 20: "vim"])
      let (supervisor, directories) = supervisor(directory, control: control)
      let actual1 = try await supervisor.state()
      #expect(actual1 == .stopped)

      try PidFile(url: directories.serverPidFile).write(10)
      let actual2 = try await supervisor.state()
      #expect(actual2 == .running(pid: 10))

      try PidFile(url: directories.serverPidFile).write(11)
      let actual3 = try await supervisor.state()
      #expect(actual3 == .stale(pid: 11))

      await control.setAlive([20])
      try PidFile(url: directories.serverPidFile).write(20)
      let actual4 = try await supervisor.state()
      #expect(actual4 == .stale(pid: 20), "a reused pid must not count as harmonyd")
    }
  }

  @Test func stopSendsTerminateAndClearsPidFile() async throws {
    try await withTemporaryDirectory { directory in
      let control = FakeProcessControl(alive: [10], names: [10: "harmonyd"])
      let (supervisor, directories) = supervisor(directory, control: control)
      try PidFile(url: directories.serverPidFile).write(10)
      try await supervisor.stop()
      #expect(await control.signals == [.terminate])
      #expect(try PidFile(url: directories.serverPidFile).read() == nil)
    }
  }

  @Test func forceStopKillsAfterGracePeriod() async throws {
    try await withTemporaryDirectory { directory in
      let control = FakeProcessControl(alive: [10], names: [10: "harmonyd"], diesOnTerminate: false)
      let (supervisor, directories) = supervisor(directory, control: control)
      try PidFile(url: directories.serverPidFile).write(10)
      try await supervisor.stop(force: true)
      #expect(await control.signals == [.terminate, .kill])
    }
  }

  @Test func stopWithoutForceWaitsAndNeverKills() async throws {
    try await withTemporaryDirectory { directory in
      let control = FakeProcessControl(alive: [10], names: [10: "harmonyd"], diesOnTerminate: false)
      let (supervisor, directories) = supervisor(directory, control: control)
      try PidFile(url: directories.serverPidFile).write(10)
      let finished = Task { try await supervisor.stop() }
      try await Task.sleep(for: .milliseconds(300))
      #expect(await control.signals == [.terminate])
      await control.setAlive([])
      try await finished.value
    }
  }

  @Test func stopOfStalePidFileOnlyCleansUp() async throws {
    try await withTemporaryDirectory { directory in
      let control = FakeProcessControl()
      let (supervisor, directories) = supervisor(directory, control: control)
      try PidFile(url: directories.serverPidFile).write(99)
      try await supervisor.stop()
      #expect(await control.signals.isEmpty)
      #expect(try PidFile(url: directories.serverPidFile).read() == nil)
    }
  }

  @Test func startRequiresABuiltServer() async throws {
    try await withTemporaryDirectory { directory in
      let (supervisor, _) = supervisor(directory, control: FakeProcessControl())
      await #expect(throws: ToolError.serverNotBuilt(directory.appending(path: "harmonyd"))) {
        try await supervisor.start()
      }
    }
  }

  @Test func statusReportsPortsFromSavedSettingsAndDefaults() {
    let status = ServerStatus.gather(
      state: .running(pid: 7),
      settings: EnvironmentSettings(values: ["HARMONY_HTTP_PORT": "3100"]),
      log: URL(fileURLWithPath: "/tmp/harmonyd.log"),
      commit: "abc1234"
    )
    #expect(status.http == "127.0.0.1:3100")
    #expect(status.syncPort == "4433")
    #expect(status.lines.first == "harmonyd  running (pid 7)")
    #expect(status.lines.contains("commit    abc1234"))
  }
}

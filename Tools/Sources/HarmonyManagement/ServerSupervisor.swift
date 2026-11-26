import Foundation

/// Starts, stops and inspects harmonyd.
public struct ServerSupervisor: Sendable {
  /// The executable name `harmonyd` runs under, checked before signalling a
  /// recorded pid so a reused pid is never killed.
  static let processName = "harmonyd"

  private let directories: HarmonyDirectories
  private let executable: URL
  private let control: any ProcessControlling
  private let console: Console
  private let policy: StopPolicy

  /// Creates a supervisor for the harmonyd at `executable`.
  public init(
    directories: HarmonyDirectories,
    executable: URL,
    control: any ProcessControlling = PlatformProcessControl.current,
    console: Console = .standard,
    policy: StopPolicy = StopPolicy()
  ) {
    self.directories = directories
    self.executable = executable
    self.control = control
    self.console = console
    self.policy = policy
  }

  private var pidFile: PidFile { PidFile(url: directories.serverPidFile) }

  /// Whether harmonyd is running.
  public func state() async throws -> ServerState {
    guard let pid = try pidFile.read() else { return .stopped }
    guard try await control.isAlive(pid) else { return .stale(pid: pid) }
    if let name = try await control.executableName(of: pid), name != Self.processName {
      return .stale(pid: pid)
    }
    return .running(pid: pid)
  }

  /// Starts harmonyd detached with the saved settings, unless it already runs.
  public func start() async throws {
    switch try await state() {
    case .running(let pid):
      console("harmonyd: already running (pid \(pid))")
      return
    case .stale:
      try pidFile.remove()
    case .stopped:
      break
    }
    guard FileManager.default.isExecutableFile(atPath: executable.path) else {
      throw ToolError.serverNotBuilt(executable)
    }
    try directories.create()
    let saved = try EnvironmentStore(url: directories.environmentFile).load()
    let command = Command(
      executable: executable.path,
      directory: directories.root,
      environment: saved.values
    )
    let pid = try ProcessRunner.startDetached(command, log: directories.serverLog)
    try pidFile.write(pid)
    try await Task.sleep(for: .seconds(1))
    guard try await control.isAlive(pid) else {
      try pidFile.remove()
      throw ToolError.serverExitedAtStartup(
        log: directories.serverLog,
        lastLines: try LogReader(url: directories.serverLog).tail(lines: 10)
      )
    }
    console("harmonyd: started (pid \(pid)), log \(directories.serverLog.path)")
  }

  /// Asks harmonyd to shut down and waits for it to exit.
  ///
  /// harmonyd finishes active runs before exiting, so this waits as long as
  /// that takes; with `force` it is killed after the grace period.
  public func stop(force: Bool = false) async throws {
    switch try await state() {
    case .stopped:
      console("harmonyd: not running")
    case .stale(let pid):
      try pidFile.remove()
      console("harmonyd: not running (removed stale pid file for \(pid))")
    case .running(let pid):
      try await terminate(pid: pid, force: force)
      try pidFile.remove()
      console("harmonyd: stopped")
    }
  }

  /// Stops, then starts.
  public func restart(force: Bool = false) async throws {
    try await stop(force: force)
    try await start()
  }

  private func terminate(pid: Int32, force: Bool) async throws {
    try await control.send(.terminate, to: pid)
    console("harmonyd: stopping (pid \(pid))")
    let clock = ContinuousClock()
    let started = clock.now
    var killed = false
    var announced = false
    while try await control.isAlive(pid) {
      let elapsed = clock.now - started
      if force, !killed, elapsed >= policy.gracePeriod {
        console("harmonyd: still running after the grace period; killing")
        try await control.send(.kill, to: pid)
        killed = true
      }
      if killed, elapsed >= policy.gracePeriod + policy.killTimeout {
        throw ToolError.wouldNotStop(pid: pid)
      }
      if !force, !announced, elapsed >= policy.announceAfter {
        console("harmonyd: waiting for active runs to finish (--force skips)")
        announced = true
      }
      try await Task.sleep(for: policy.pollInterval)
    }
  }
}

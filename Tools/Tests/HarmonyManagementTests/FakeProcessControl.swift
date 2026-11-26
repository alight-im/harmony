import HarmonyManagement

/// A process table in memory: signals change what is alive.
actor FakeProcessControl: ProcessControlling {
  var alive: Set<Int32>
  var names: [Int32: String]
  /// Whether SIGTERM ends a process (a process that ignores it needs SIGKILL).
  var diesOnTerminate: Bool
  private(set) var signals: [ProcessSignal] = []

  init(alive: Set<Int32> = [], names: [Int32: String] = [:], diesOnTerminate: Bool = true) {
    self.alive = alive
    self.names = names
    self.diesOnTerminate = diesOnTerminate
  }

  func isAlive(_ pid: Int32) -> Bool { alive.contains(pid) }

  func send(_ signal: ProcessSignal, to pid: Int32) {
    signals.append(signal)
    if signal == .kill || diesOnTerminate { alive.remove(pid) }
  }

  func executableName(of pid: Int32) -> String? { names[pid] }
}

extension FakeProcessControl {
  /// Replaces the set of live processes.
  func setAlive(_ pids: Set<Int32>) { alive = pids }
}

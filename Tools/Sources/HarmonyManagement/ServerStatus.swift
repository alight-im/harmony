import Foundation

/// What `status` reports about harmonyd.
public struct ServerStatus: Sendable, Equatable {
  /// Whether harmonyd runs.
  public var state: ServerState
  /// The HTTP address it listens on (health checks, uploads).
  public var http: String
  /// The UDP port sync (QUIC) listens on.
  public var syncPort: String
  /// The source checkout's commit, when git can tell.
  public var commit: String?
  /// The log file.
  public var log: URL

  /// Gathers the status from the saved settings and a state check.
  public static func gather(
    state: ServerState,
    settings: EnvironmentSettings,
    log: URL,
    commit: String?
  ) -> ServerStatus {
    func value(_ key: String) -> String {
      settings.values[key] ?? KnownSetting.all.first { $0.key == key }?.defaultValue ?? ""
    }
    return ServerStatus(
      state: state,
      http: "\(value("HARMONY_HTTP_HOST")):\(value("HARMONY_HTTP_PORT"))",
      syncPort: value("HARMONY_SYNC_PORT"),
      commit: commit,
      log: log
    )
  }

  /// The report, one line each.
  public var lines: [String] {
    var lines: [String] = []
    switch state {
    case .running(let pid): lines.append("harmonyd  running (pid \(pid))")
    case .stopped: lines.append("harmonyd  stopped")
    case .stale(let pid): lines.append("harmonyd  stopped (stale pid file for \(pid))")
    }
    lines.append("http      \(http)")
    lines.append("sync      udp \(syncPort) (QUIC)")
    if let commit { lines.append("commit    \(commit)") }
    lines.append("log       \(log.path)")
    return lines
  }
}

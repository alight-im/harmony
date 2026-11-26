import Foundation

/// harmonyd's state on the box, read from ``BoxScript/status``.
public struct BoxStatus: Codable, Sendable, Equatable {
  /// systemd's state: `active`, `activating`, `failed`, …
  public var state: String
  /// When it last started, as systemd says it.
  public var since: String
  public var pid: Int?
  /// When the running binary was installed (seconds since 1970).
  public var installed: Int?
  /// When the binary a rollback would restore was installed; nil without one.
  public var previous: Int?
  /// Memory in MB.
  public var memoryTotal: Int?
  public var memoryAvailable: Int?
  /// Disk in GB.
  public var diskTotal: Int?
  public var diskAvailable: Int?

  /// Reads the `key=value` lines the status script prints.
  public init(lines: [String]) {
    var values: [String: String] = [:]
    for line in lines {
      guard let equals = line.firstIndex(of: "=") else { continue }
      values[String(line[..<equals])] = String(line[line.index(after: equals)...])
    }
    state = values["active"] ?? "unknown"
    since = values["since"] ?? ""
    pid = values["pid"].flatMap(Int.init)
    installed = values["binary"].flatMap(Int.init)
    previous = values["previous"].flatMap(Int.init)
    memoryTotal = values["memory_total"].flatMap(Int.init)
    memoryAvailable = values["memory_available"].flatMap(Int.init)
    diskTotal = values["disk_total"].flatMap(Int.init)
    diskAvailable = values["disk_available"].flatMap(Int.init)
  }

  /// One line per value, for people.
  public var summary: String {
    func date(_ seconds: Int?) -> String {
      seconds.map { Date(timeIntervalSince1970: Double($0)).formatted(date: .abbreviated, time: .shortened) } ?? "none"
    }
    return """
      harmonyd: \(state) since \(since.isEmpty ? "—" : since) (pid \(pid.map(String.init) ?? "—"))
      binary: installed \(date(installed)); rollback: \(date(previous))
      memory: \(memoryAvailable.map(String.init) ?? "?") of \(memoryTotal.map(String.init) ?? "?") MB available
      disk: \(diskAvailable.map(String.init) ?? "?") of \(diskTotal.map(String.init) ?? "?") GB available
      """
  }
}

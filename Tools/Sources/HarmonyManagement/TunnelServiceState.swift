/// Where a standalone tunnel's service stands, as the platform's service
/// manager reports it.
public struct TunnelServiceState: Encodable, Sendable, Equatable {
  /// Whether the service manager knows the service (it was installed).
  public var installed: Bool
  /// Whether its process runs now.
  public var running: Bool
  /// The process id, when the service manager reports one.
  public var pid: Int?
  /// The service manager's own word for the state (`running`, `active`,
  /// `Ready`, …), for people.
  public var detail: String

  public init(installed: Bool, running: Bool, pid: Int?, detail: String) {
    self.installed = installed
    self.running = running
    self.pid = pid
    self.detail = detail
  }
}

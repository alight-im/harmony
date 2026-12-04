import HarmonyCore
import Observation

/// The computers the account set up to run Work's tools (docs/DATA.md,
/// Tunnel).
///
/// Run it from the view's task; it keeps the subscription until cancelled.
@MainActor
@Observable
public final class TunnelDevicesModel {
  /// Oldest first. A running computer changes its row every few seconds to
  /// say so: a view that shows no more than names reads ``names``.
  public private(set) var devices: [TunnelDevice] = []
  /// Each computer's name by its `device`. Changes only when a computer is
  /// added, renamed or removed.
  public private(set) var names: [String: String] = [:]
  /// Whether the server has confirmed ``devices`` in this session.
  public private(set) var isSynced = false
  /// The last failure of the subscription.
  public private(set) var failure: (any Error)?

  private let connection: HarmonyConnection

  public init(connection: HarmonyConnection) {
    self.connection = connection
  }

  /// The person's machines: every computer but Cloud, which the apps show
  /// as Cloud itself (docs/DATA.md, Where a conversation works).
  public var machines: [TunnelDevice] { devices.filter { !$0.isCloud } }

  /// The account's Cloud computer, once its tunnel registered.
  public var cloud: TunnelDevice? { devices.first(where: \.isCloud) }

  /// The computer `device`, when the account has it.
  public func device(_ device: String) -> TunnelDevice? {
    devices.first { $0.device == device }
  }

  private let live = LiveSnapshots()

  /// Subscribes to the devices until the calling task is cancelled.
  public func run() async {
    do {
      for try await snapshot in connection.tunnelDevices() {
        // A heartbeat only re-sends when the computer was seen.
        let rows = snapshot.value.map { LiveRow($0.device, $0.name) }
        live.apply(rows, isSynced: snapshot.isSynced) { self.receive(snapshot.value, isSynced: snapshot.isSynced) }
      }
    } catch {
      failure = error
    }
  }

  func receive(_ devices: [TunnelDevice], isSynced: Bool) {
    self.devices = devices
    let names = Dictionary(devices.map { ($0.device, $0.name) }, uniquingKeysWith: { first, _ in first })
    if names != self.names { self.names = names }
    if isSynced != self.isSynced { self.isSynced = isSynced }
  }

  /// Removes `device` and its calls.
  public func remove(_ device: String) async throws {
    try await connection.deleteTunnelDevice(TunnelDeviceTarget(device: device))
  }

  /// Shows `device` as `name` from now on.
  public func rename(_ device: String, to name: String) async throws {
    try await connection.renameTunnelDevice(TunnelDeviceRename(device: device, name: name))
  }

  public func dismissFailure() { failure = nil }
}

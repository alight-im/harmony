import HarmonyCore
import Observation

/// The computers the account set up to run Work's tools (docs/DATA.md,
/// Tunnel).
///
/// Run it from the view's task; it keeps the subscription until cancelled.
@MainActor
@Observable
public final class TunnelDevicesModel {
  /// Oldest first.
  public private(set) var devices: [TunnelDevice] = []
  /// Whether the server has confirmed ``devices`` in this session.
  public private(set) var isSynced = false
  /// The last failure of the subscription or an action.
  public private(set) var failure: (any Error)?

  private let connection: HarmonyConnection

  public init(connection: HarmonyConnection) {
    self.connection = connection
  }

  /// The computer `device`, when the account has it.
  /// The person's machines: every computer but Cloud, which the apps show
  /// as Cloud itself (docs/DATA.md, Where a conversation works).
  public var machines: [TunnelDevice] { devices.filter { !$0.isCloud } }

  /// The account's Cloud computer, once its tunnel registered.
  public var cloud: TunnelDevice? { devices.first(where: \.isCloud) }

  public func device(_ device: String) -> TunnelDevice? {
    devices.first { $0.device == device }
  }

  /// Subscribes to the devices until the calling task is cancelled.
  public func run() async {
    do {
      for try await snapshot in connection.tunnelDevices() {
        devices = snapshot.value
        isSynced = snapshot.isSynced
      }
    } catch {
      failure = error
    }
  }

  /// Removes `device` and its calls.
  public func remove(_ device: String) async {
    do { try await connection.deleteTunnelDevice(TunnelDeviceTarget(device: device)) } catch is CancellationError { return } catch {
      failure = error
    }
  }

  public func dismissFailure() { failure = nil }
}

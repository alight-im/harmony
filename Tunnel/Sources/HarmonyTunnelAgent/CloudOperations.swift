import Foundation
import HarmonyClient
import HarmonyCore
import HarmonyHSR
import HarmonyTunnelConfiguration

/// Runs `HSR.cloud` calls for the account the tunnel signs in as
/// (docs/DATA.md, Where a conversation works).
struct CloudOperations {
  let connection: HarmonyConnection

  func perform(_ payload: Data) async throws -> Data {
    switch try HSRWire.decode(HSRCloudAction.self, from: payload) {
    case .status:
      guard let cloud = try await connection.cloud().first(where: { $0.isSynced })?.value else {
        throw HarmonyError.unexpectedAnswer
      }
      return try HSRWire.encode(HSRCloudStatus(
        state: cloud.state.rawValue, desired: cloud.desired?.rawValue, sandbox: cloud.sandbox,
        online: cloud.isOnline(at: TunnelAgent.now()), error: cloud.error))
    case .set(let desired):
      guard let desire = CloudComputerDesire(rawValue: desired) else { throw CloudOperationError.unknownDesire(desired) }
      try await connection.setCloud(desire)
      return try HSRWire.encode(true)
    case .defaultComputer:
      return try HSRWire.encode(try ComputerPick.stored().device)
    case .use(let computer):
      guard let computer, computer.caseInsensitiveCompare("cloud") != .orderedSame else {
        try ComputerPick(device: nil).save()
        return try HSRWire.encode(String?.none)
      }
      guard let devices = try await connection.tunnelDevices().first(where: { $0.isSynced })?.value else {
        throw HarmonyError.unexpectedAnswer
      }
      let machine = TunnelDeviceRecord.machine(of:)
      guard let found = devices.first(where: { $0.device == computer || machine($0.device) == computer })
        ?? devices.first(where: { $0.name.caseInsensitiveCompare(computer) == .orderedSame })
      else { throw CloudOperationError.noComputer(computer) }
      let picked = found.isCloud ? nil : found.device
      try ComputerPick(device: picked).save()
      return try HSRWire.encode(picked)
    }
  }
}

/// Why an `HSR.cloud` call was refused.
enum CloudOperationError: Error, LocalizedError {
  case unknownDesire(String)
  case noComputer(String)

  var errorDescription: String? {
    switch self {
    case .unknownDesire(let desired): "\(desired) is not running, paused or deleted"
    case .noComputer(let computer): "no computer of yours is \(computer)"
    }
  }
}

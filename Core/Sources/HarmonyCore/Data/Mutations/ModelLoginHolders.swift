import KwiftDB

/// Checks on the computer a new login is for (docs/DATA.md, Model logins).
enum ModelLoginHolders {
  /// Refuses a sign-in for a computer that is not one of `owner`'s.
  static func requireDevice(_ device: String, of owner: String, rows: HarmonyRows) async throws {
    try Check.id(device, "device")
    guard try await rows.find(TunnelDeviceRecord.Key(owner: owner, device: device)) != nil else {
      throw FunctionFailure.refused("the computer \(device) is not one of yours")
    }
  }
}

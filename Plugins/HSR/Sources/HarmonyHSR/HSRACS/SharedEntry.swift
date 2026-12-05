/// A named operation on the shared account and ACS addresses.
public enum HSRACSEntryAction: String, Sendable, Codable, CaseIterable {
  case status, prepare, publish, restore
}

/// The serving regions, without provider credentials or private addresses.
public struct HSRACSEntryReport: Codable, Equatable, Sendable {
  public let control: String
  public let account: String
  public let regions: [String]
  public let connected: [String]
  public let prepared: Bool
  public let sharedControl: Bool
  public let sharedAccount: Bool
}

extension HSRACS {
  /// Inspects the two entry names by default. Preparation keeps DNS intact.
  /// Publication requires a connector in each configured region.
  public static func sharedEntry(_ action: HSRACSEntryAction = .status, home: String? = nil,
                                 zone: String? = nil, providerAccount: String? = nil,
                                 on machine: String? = nil) throws -> HSRACSEntryReport {
    let request = HSRACSRequest(region: home, id: providerAccount, state: action.rawValue, name: zone)
    return try call("fleet.entry", request, on: machine)
  }
}

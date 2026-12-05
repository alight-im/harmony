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
  /// The region managing shared addresses and optional provider identifiers.
  public struct EntryOptions: HSRRequest, Equatable {
    /// The region handling this request.
    public var home: String?
    /// The DNS zone, paired with the provider account.
    public var zone: String?
    /// The account managing the DNS zone.
    public var providerAccount: String?

    public init() {}
  }

  /// Inspects the two entry names by default. Preparation keeps DNS intact.
  /// Publication requires a connector in each configured region.
  public static func sharedEntry(_ action: HSRACSEntryAction = .status, options: EntryOptions = EntryOptions(),
                                 on machine: String? = nil) throws -> HSRACSEntryReport {
    try call("fleet.entry", HSRACSRequest(
      region: options.home, id: options.providerAccount, state: action.rawValue, name: options.zone), on: machine)
  }
}

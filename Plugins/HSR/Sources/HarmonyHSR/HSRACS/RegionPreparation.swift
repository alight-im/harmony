/// A production foundation verified by its home controller. The owner still
/// needs to adopt the plan and approve each launch separately.
public struct HSRACSRegionPreparation: Codable, Equatable, Sendable {
  /// The destination region.
  public let region: String
  /// The shared placement zone for both roles.
  public let zone: String
  /// The verified regional image.
  public let image: String
  /// The regional ACS hostname.
  public let control: String
  /// The regional Alight Account hostname.
  public let account: String
  /// Whether this controller already uses the new fleet plan.
  public let adopted: Bool
}

extension HSRACS {
  /// Overrides for preparing one destination region.
  public struct PreparationOptions: HSRRequest, Equatable {
    /// The region handling preparation.
    public var home: String?
    /// The destination machine image.
    public var image: String?
    /// The DNS zone, paired with the provider account.
    public var zone: String?
    /// The account managing the DNS zone.
    public var providerAccount: String?

    public init() {}
  }

  /// Prepare the destination region without launching machines. Leave the
  /// image and both Cloudflare identifiers empty for managed discovery.
  public static func prepareRegion(_ target: String, options: PreparationOptions = PreparationOptions(),
                                   on machine: String? = nil) throws -> HSRACSRegionPreparation {
    try call("fleet.prepareRegion", HSRACSRequest(region: options.home, id: target, name: options.providerAccount,
      image: options.image, zone: options.zone), on: machine)
  }
}

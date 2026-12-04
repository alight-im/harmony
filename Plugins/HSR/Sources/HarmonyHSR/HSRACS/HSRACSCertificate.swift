/// Certificate health without certificate material or private keys.
public struct HSRACSCertificate: Codable, Sendable, Equatable {
  /// Current state evaluated on the host.
  public enum State: String, Codable, Sendable {
    case awaitingVerification, readyForIssuance, active, expiring, renewalFailed, expired, unknownExpiry
  }
  /// Identifier used for subsequent changes.
  public let id: String
  /// Registered hostname.
  public let name: String
  /// Project that owns this claim.
  public let project: String
  /// Certificate lifecycle state.
  public let state: State
  /// Leaf expiration in Unix seconds.
  public let expires: Double?
  /// Automatic order or retry in Unix seconds, when scheduled.
  public let renews: Double?
  /// DNS TXT record name for an unverified claim.
  public let proofName: String?
  /// DNS TXT record value for an unverified claim.
  public let proofValue: String?

  /// Constructs the host's public certificate summary.
  public init(id: String, name: String, project: String, state: State, expires: Double?, renews: Double?,
              proofName: String? = nil, proofValue: String? = nil) {
    self.id = id
    self.name = name
    self.project = project
    self.state = state
    self.expires = expires
    self.renews = renews
    self.proofName = proofName
    self.proofValue = proofValue
  }
}

/// One bounded project inventory page.
public struct HSRACSCertificatePage: Codable, Sendable, Equatable {
  /// The claims returned in this page.
  public let items: [HSRACSCertificate]
  /// Resume here to retrieve another page, or nil when complete.
  public let nextOffset: Int?

  /// Creates a page with the control plane's continuation.
  public init(items: [HSRACSCertificate], nextOffset: Int?) {
    self.items = items
    self.nextOffset = nextOffset
  }
}

extension HSRACS {
  /// Lists one page of claims for a project.
  public static func certificates(in project: String, offset: Int = 0, limit: Int = 20,
                                  region: String? = nil, on host: String? = nil) throws -> HSRACSCertificatePage {
    try call("certificates.list", HSRACSRequest(region: region, project: project, limit: limit, offset: offset), on: host)
  }

  /// Retrieves a claim and its current status.
  public static func certificate(_ id: String, region: String? = nil, on host: String? = nil) throws -> HSRACSCertificate {
    try call("certificates.get", HSRACSRequest(region: region, id: id), on: host)
  }

  /// Registers a hostname and returns its DNS challenge.
  public static func registerDomain(_ name: String, in project: String, region: String? = nil,
                                    on host: String? = nil) throws -> HSRACSCertificate {
    try call("certificates.register", HSRACSRequest(region: region, project: project, name: name), on: host)
  }

  /// Checks the domain's published TXT proof.
  public static func verifyDomain(_ id: String, region: String? = nil, on host: String? = nil) throws -> HSRACSCertificate {
    try call("certificates.verify", HSRACSRequest(region: region, id: id), on: host)
  }

  /// Orders an automatically renewing certificate for the hostname.
  public static func issueCertificate(for id: String, includingSubdomains: Bool = false,
                                      region: String? = nil, on host: String? = nil) throws -> HSRACSCertificate {
    try call(includingSubdomains ? "certificates.wildcard" : "certificates.issue",
             HSRACSRequest(region: region, id: id), on: host)
  }

  /// Requests renewal now without changing the configured schedule.
  public static func renewCertificate(_ id: String, region: String? = nil, on host: String? = nil) throws -> HSRACSCertificate {
    try call("certificates.renew", HSRACSRequest(region: region, id: id), on: host)
  }

  /// Enables or pauses automatic orders for an existing managed certificate.
  public static func setAutomaticRenewal(_ enabled: Bool, for id: String, region: String? = nil,
                                        on host: String? = nil) throws -> HSRACSCertificate {
    try call(enabled ? "certificates.enable" : "certificates.pause", HSRACSRequest(region: region, id: id), on: host)
  }
}

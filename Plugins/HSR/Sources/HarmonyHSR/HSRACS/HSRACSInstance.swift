// Part of the App's declared script API (PLUGIN_ARCHITECTURE.md, Script
// interfaces): `hsr-package --script-api` extracts the `HSRACS` module's
// interface from it, and the App's plugin shares its types.

/// A ACS virtual machine: its desired `state` and the `reported` state its host agent reached.
public struct HSRACSInstance: Codable, Sendable, Equatable {
  /// The instance id.
  public var id: String
  /// Its name.
  public var name: String
  /// Its project.
  public var project: String?
  /// Its region.
  public var region: String?
  /// Its availability zone.
  public var zone: String?
  /// The host it is placed on.
  public var host: String?
  /// The machine image it boots.
  public var image: String?
  /// Its CPUs, memory and boot storage.
  public var size: HSRACSCapacity?
  /// The desired state: `provisioning`, `running`, `stopped`, `migrating`, `failed` or
  /// `terminated`.
  public var state: String?
  /// The state the host agent last reported.
  public var reported: String?
  /// Its private address in its subnet.
  public var privateIp: String?
  /// Its public address, when it has one.
  public var publicIp: String?
  /// Its virtual network.
  public var network: String?
  /// Its subnet.
  public var subnet: String?
  /// Its instance type, when launched from one.
  public var instanceType: String?
  /// When it was created (ISO 8601).
  public var createdAt: String?
  /// When it last started (ISO 8601).
  public var startedAt: String?
  /// Its tags.
  public var tags: [String: String]?

  /// A Instance from its parts.
  public init(
    id: String, name: String, project: String? = nil, region: String? = nil, zone: String? =
    nil, host: String? = nil, image: String? = nil, size: HSRACSCapacity? = nil, state: String?
    = nil, reported: String? = nil, privateIp: String? = nil, publicIp: String? = nil, network:
    String? = nil, subnet: String? = nil, instanceType: String? = nil, createdAt: String? = nil,
    startedAt: String? = nil, tags: [String: String]? = nil
  ) {
    self.id = id
    self.name = name
    self.project = project
    self.region = region
    self.zone = zone
    self.host = host
    self.image = image
    self.size = size
    self.state = state
    self.reported = reported
    self.privateIp = privateIp
    self.publicIp = publicIp
    self.network = network
    self.subnet = subnet
    self.instanceType = instanceType
    self.createdAt = createdAt
    self.startedAt = startedAt
    self.tags = tags
  }
}

/// A per-instance ceiling in exact bytes. Nil means the ordinary allowance applies.
public struct HSRACSOutboundQuota: Codable, Equatable, Sendable {
  public let project: String
  public let instance: String
  public let bytesPerDay: Int64?
  public let fromUTC: String
  public let previousBytesPerDay: Int64?
}

/// A scheduled change to the instance ceiling. Removing it requires an explicit instruction.
public struct HSRACSOutboundChange: Codable, Equatable, Sendable {
  public let bytesPerDay: Int64?
  public let fromUTC: String
  public let inherit: Bool

  public init(bytesPerDay: Int64, fromUTC: String) {
    self.bytesPerDay = bytesPerDay
    self.fromUTC = fromUTC
    inherit = false
  }

  public init(inheritFromUTC date: String) {
    bytesPerDay = nil
    fromUTC = date
    inherit = true
  }
}

/// Instance health and effective outbound allowance. Times are Unix seconds.
public struct HSRACSInstanceStatus: Codable, Sendable {
  public struct Plane: Codable, Sendable {
    public let status: String
  }

  public struct Outbound: Codable, Sendable {
    public enum Status: String, Codable, Sendable {
      case unknown, disabled, exhausted, available
    }
    public let status: Status
    /// Exact decimal bytes, including values beyond JSON's lossless integer range.
    public let remainingBytes: String?
    public let measuredAt: Double?
    public let resetsAt: Double?
  }

  public let instanceId: String
  public let instanceState: String
  public let reportedState: String?
  public let systemStatus: Plane
  public let instanceStatus: Plane
  public let reachability: String
  public let observedAt: Double?
  public let observedState: String?
  public let outbound: Outbound
}

extension HSRACS {
  /// Read one guest's measured status without fetching its configuration.
  public static func instanceStatus(_ id: String, region: String? = nil, on host: String? = nil) throws -> HSRACSInstanceStatus {
    try call("instances.status", HSRACSRequest(region: region, id: id), on: host)
  }

  /// Read the current and scheduled UTC-day ceiling for a guest.
  public static func outboundQuota(instance: String, project: String, region: String? = nil,
                                   on host: String? = nil) throws -> HSRACSOutboundQuota {
    try call("quota.outbound", HSRACSRequest(region: region, id: instance, project: project), on: host)
  }

  /// Apply a daily ceiling or restore the inherited allowance today or tomorrow UTC.
  public static func setOutboundQuota(instance: String, project: String, change: HSRACSOutboundChange,
                                      region: String? = nil, on host: String? = nil) throws -> HSRACSOutboundQuota {
    try call("quota.setOutbound", HSRACSRequest(region: region, id: instance, project: project, outboundChange: change), on: host)
  }
}

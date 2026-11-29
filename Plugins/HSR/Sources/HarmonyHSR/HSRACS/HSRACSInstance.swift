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

// Part of the App's declared script API (PLUGIN_ARCHITECTURE.md, Script
// interfaces): `hsr-package --script-api` extracts the `HSRACS` module's
// interface from it, and the App's plugin shares its types.

/// The arguments of a ACS call, shared by the script API and the ACS App's
/// HSR plugin, which turns them into a `acs` invocation. Credentials are
/// never here: `acs` reads `ACS_ADDRESS` and `ACS_TOKEN` from the computer's
/// environment (or `~/.acs/config.json`), and bodies that may hold secrets
/// reach it on standard input, never in its argument list.
public struct HSRACSRequest: Codable, Sendable, Equatable {
  /// The region to act in: a region name from `HSRACS.regions()` or a
  /// control plane URL; nil for the default control plane.
  public var region: String?
  /// The resource the call acts on.
  public var id: String?
  /// A project, to create in or to filter by.
  public var project: String?
  /// A state to filter by.
  public var state: String?
  /// A name: of a new instance, secret, key or record.
  public var name: String?
  /// An instance's machine image.
  public var image: String?
  /// An instance type, such as `t.small`.
  public var instanceType: String?
  /// Virtual CPUs.
  public var cpus: Int?
  /// Memory in MiB.
  public var memoryMib: Int?
  /// Boot storage in GiB.
  public var bootGib: Int?
  /// A virtual network.
  public var network: String?
  /// A subnet.
  public var subnet: String?
  /// An instance's user data.
  public var userData: String?
  /// Tags for a new resource.
  public var tags: [String: String]?
  /// A worker function's code (a storage ARN).
  public var code: String?
  /// A version: a number or an alias name.
  public var version: String?
  /// An invocation payload, sent on standard input.
  public var payload: String?
  /// How long a synchronous invocation waits.
  public var waitSeconds: Int?
  /// A worker function, to filter invocations by.
  public var function: String?
  /// At most this many results.
  public var limit: Int?
  /// Results to skip.
  public var offset: Int?
  /// A log group.
  public var group: String?
  /// A log stream.
  public var stream: String?
  /// Only the last this many lines.
  public var tail: Int?
  /// Only lines containing this text, ignoring case.
  public var filter: String?
  /// A vault.
  public var vault: String?
  /// A path inside a vault, or a request path for `call`.
  public var path: String?
  /// A path inside the Work folder.
  public var localPath: String?
  /// A share link's lifetime in seconds.
  public var ttlSeconds: Int?
  /// A secret's value, sent on standard input.
  public var value: String?
  /// A DNS zone.
  public var zone: String?
  /// A DNS record type.
  public var recordType: String?
  /// A DNS record's TTL in seconds.
  public var ttl: Int?
  /// An API key's principal, or an audit filter.
  public var principal: String?
  /// An audit action filter.
  public var action: String?
  /// Plan only, without changing anything (`acs apply --dry-run`).
  public var dryRun: Bool?
  /// Delete what the spec does not declare (`acs apply --prune`).
  public var prune: Bool?
  /// An HTTP method, for `call`.
  public var method: String?
  /// A JSON body, for `call`; sent on standard input.
  public var body: String?

  /// A request with only the fields a call needs.
  public init(
    region: String? = nil, id: String? = nil, project: String? = nil, state: String? = nil, name: String? = nil,
    image: String? = nil, instanceType: String? = nil, cpus: Int? = nil, memoryMib: Int? = nil, bootGib: Int? = nil,
    network: String? = nil, subnet: String? = nil, userData: String? = nil, tags: [String: String]? = nil,
    code: String? = nil, version: String? = nil, payload: String? = nil, waitSeconds: Int? = nil,
    function: String? = nil, limit: Int? = nil, offset: Int? = nil, group: String? = nil, stream: String? = nil,
    tail: Int? = nil, filter: String? = nil, vault: String? = nil, path: String? = nil, localPath: String? = nil,
    ttlSeconds: Int? = nil, value: String? = nil, zone: String? = nil, recordType: String? = nil, ttl: Int? = nil,
    principal: String? = nil, action: String? = nil, dryRun: Bool? = nil, prune: Bool? = nil,
    method: String? = nil, body: String? = nil
  ) {
    self.region = region
    self.id = id
    self.project = project
    self.state = state
    self.name = name
    self.image = image
    self.instanceType = instanceType
    self.cpus = cpus
    self.memoryMib = memoryMib
    self.bootGib = bootGib
    self.network = network
    self.subnet = subnet
    self.userData = userData
    self.tags = tags
    self.code = code
    self.version = version
    self.payload = payload
    self.waitSeconds = waitSeconds
    self.function = function
    self.limit = limit
    self.offset = offset
    self.group = group
    self.stream = stream
    self.tail = tail
    self.filter = filter
    self.vault = vault
    self.path = path
    self.localPath = localPath
    self.ttlSeconds = ttlSeconds
    self.value = value
    self.zone = zone
    self.recordType = recordType
    self.ttl = ttl
    self.principal = principal
    self.action = action
    self.dryRun = dryRun
    self.prune = prune
    self.method = method
    self.body = body
  }
}

// Part of the App's declared script API (PLUGIN_ARCHITECTURE.md, Script
// interfaces): `hsr-package --script-api` extracts the `HSRACS` module's
// interface from it, and the App's plugin shares its types.

/// The release IDs used by the boot assembly operation.
public struct HSRACSBootSources: Codable, Sendable, Equatable {
  /// Supplies the boot program and the other unchanged components.
  public let base: String
  /// Supplies the control plane. Omit together with the account service for a worker loader update.
  public let controlPlane: String?
  /// Supplies Alight Account alongside the control plane.
  public let account: String?
  /// Supplies the instance service.
  public let instance: String
  /// Supplies the host agent and guest initializer for a worker or a full regional release.
  public let worker: String?

  public init(base: String, controlPlane: String? = nil, account: String? = nil, instance: String, worker: String? = nil) {
    self.base = base
    self.controlPlane = controlPlane
    self.account = account
    self.instance = instance
    self.worker = worker
  }
}

/// One request to the host's ACS SDK. Authentication stays on the host.
public struct HSRACSRequest: Codable, Sendable, Equatable {
  /// An advertised region name, or nil for the host's control plane.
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
  /// An invocation payload.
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
  /// A file or folder path inside a vault.
  public var path: String?
  /// A path inside the Work folder.
  public var localPath: String?
  /// A share link's lifetime in seconds.
  public var ttlSeconds: Int?
  /// A secret's value.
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
  /// Plan only, without changing anything.
  public var dryRun: Bool?
  /// Delete what the spec does not declare.
  public var prune: Bool?
  /// Resume a log stream after this event sequence.
  public var after: Int?
  /// Fleet machines explicitly selected for a release.
  public var machines: [String]?
  /// The current reader expected when replacing a Mail binding.
  public var previousMailAccount: String?
  /// The confirmed personal subscription selected by the service owner.
  public var subscriptionPlan: HSRACSSubscriptionPlan?
  /// A future UTC expiration for a grant. Omitted on revocation.
  public var subscriptionExpiry: String?

  /// Expected retained disk of the running controller.
  public var volume: String?
  /// Expected IPv6 address on the controller.
  public var address: String?

  /// Desired resources to preview in a stack plan.
  public var stackDefinition: HSRACSStackDefinition?
  /// Whether to suspend automatic repairs.
  public var stackPaused: Bool?
  /// The reviewed plan to apply.
  public var stackPlan: HSRACSStackVersion?
  /// Explicit confirmation for releasing existing bindings.
  public var confirmingRelease: Bool?
  /// Exclusive revision bound when paging through stack history.
  public var beforeRevision: Int?
  /// Sources for a boot assembly, independent of deployment or publication.
  public var bootSources: HSRACSBootSources?
  /// Regional role to quote through the home control plane.
  public var launchRole: HSRACSLaunchRole?
  /// The exact priced preview that the operator reviewed.
  public var launchPlan: HSRACSRegionLaunch?
  /// Explicit approval of the preview and promotion.
  public var promote: Bool?
  /// Explicit ceiling or restoration for an instance's UTC-day outbound traffic.
  public var outboundChange: HSRACSOutboundChange?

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
    after: Int? = nil, machines: [String]? = nil,
    previousMailAccount: String? = nil, subscriptionPlan: HSRACSSubscriptionPlan? = nil, subscriptionExpiry: String? = nil,
    volume: String? = nil, address: String? = nil,
    stackDefinition: HSRACSStackDefinition? = nil, stackPaused: Bool? = nil, stackPlan: HSRACSStackVersion? = nil,
    confirmingRelease: Bool? = nil, beforeRevision: Int? = nil, bootSources: HSRACSBootSources? = nil,
    launchRole: HSRACSLaunchRole? = nil, launchPlan: HSRACSRegionLaunch? = nil, promote: Bool? = nil,
    outboundChange: HSRACSOutboundChange? = nil
  ) {
    self.region = region
    self.volume = volume
    self.address = address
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
    self.after = after
    self.machines = machines
    self.previousMailAccount = previousMailAccount
    self.subscriptionPlan = subscriptionPlan
    self.subscriptionExpiry = subscriptionExpiry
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
    self.stackDefinition = stackDefinition
    self.stackPaused = stackPaused
    self.stackPlan = stackPlan
    self.confirmingRelease = confirmingRelease
    self.beforeRevision = beforeRevision
    self.bootSources = bootSources
    self.launchRole = launchRole
    self.launchPlan = launchPlan
    self.promote = promote
    self.outboundChange = outboundChange
  }
}

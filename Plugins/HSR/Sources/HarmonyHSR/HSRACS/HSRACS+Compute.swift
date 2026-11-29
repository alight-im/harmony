// Part of the App's declared script API (PLUGIN_ARCHITECTURE.md, Script
// interfaces): `hsr-package --script-api` extracts the `HSRACS` module's
// interface from it, and the App's plugin shares its types.

/// Virtual machines and the hosts that run them.
extension HSRACS {
  /// The filters of `instances`, set in any order:
  /// `HSRACS.Instances().project("web").state("running")`.
  public struct Instances: HSRRequest, Equatable {
    /// Only this project's instances.
    public var project: String?
    /// Only the instances in this desired state (`running`, `stopped`, …).
    public var state: String?
    /// The region: a name from `regions()` or a control plane URL; the
    /// computer's default control plane when nil.
    public var region: String?

    public init() {}
  }

  /// The options of `launchInstance`, set in any order:
  /// `HSRACS.LaunchInstance().image("ubuntu-24.04").instanceType("t.small")`.
  public struct LaunchInstance: HSRRequest, Equatable {
    /// The machine image.
    public var image: String?
    /// An instance type, such as `t.small`; or size it with `cpus`,
    /// `memoryMib` and `bootGib`.
    public var instanceType: String?
    /// Virtual CPUs.
    public var cpus: Int?
    /// Memory in MiB.
    public var memoryMib: Int?
    /// Boot storage in GiB.
    public var bootGib: Int?
    /// A virtual network.
    public var network: String?
    /// A subnet of the network.
    public var subnet: String?
    /// The instance's user data.
    public var userData: String?
    /// Tags for the instance.
    public var tags: [String: String]?
    /// The region; the computer's default control plane when nil.
    public var region: String?

    public init() {}
  }

  /// The region's instances, all of them or those the filter's `project`
  /// and `state` select: `instances(HSRACS.Instances().state("running"))`.
  public static func instances(_ filter: Instances = Instances(), on machine: String? = nil) throws -> [HSRACSInstance] {
    try call(
      "instances.list", HSRACSRequest(region: filter.region, project: filter.project, state: filter.state), on: machine)
  }

  /// One instance, with its desired and reported state.
  public static func instance(_ id: String, region: String? = nil, on machine: String? = nil) throws -> HSRACSInstance {
    try call("instances.get", HSRACSRequest(region: region, id: id), on: machine)
  }

  /// Launches an instance called `name` in `project`, from the options'
  /// `image`, sized by `instanceType` or by `cpus`, `memoryMib` and
  /// `bootGib`, optionally in a `network` and `subnet`:
  /// `launchInstance(name: "web-1", project: "web", HSRACS.LaunchInstance().image("ubuntu-24.04").instanceType("t.small"))`.
  /// Answers it while it is still provisioning.
  public static func launchInstance(
    name: String, project: String, _ options: LaunchInstance = LaunchInstance(), on machine: String? = nil
  ) throws -> HSRACSInstance {
    try call(
      "instances.launch",
      HSRACSRequest(
        region: options.region, project: project, name: name, image: options.image, instanceType: options.instanceType,
        cpus: options.cpus, memoryMib: options.memoryMib, bootGib: options.bootGib, network: options.network,
        subnet: options.subnet, userData: options.userData, tags: options.tags),
      on: machine)
  }

  /// Starts a stopped instance.
  public static func startInstance(_ id: String, region: String? = nil, on machine: String? = nil) throws -> HSRACSInstance {
    try call("instances.start", HSRACSRequest(region: region, id: id), on: machine)
  }

  /// Stops a running instance; its volumes are kept.
  public static func stopInstance(_ id: String, region: String? = nil, on machine: String? = nil) throws -> HSRACSInstance {
    try call("instances.stop", HSRACSRequest(region: region, id: id), on: machine)
  }

  /// Terminates an instance for good. Destructive: it cannot be started again.
  public static func terminateInstance(
    _ id: String, region: String? = nil, on machine: String? = nil
  ) throws -> HSRACSDeleted {
    try call("instances.terminate", HSRACSRequest(region: region, id: id), on: machine)
  }

  /// The guest console output its host captured.
  public static func instanceConsole(_ id: String, region: String? = nil, on machine: String? = nil) throws -> String {
    try call("instances.console", HSRACSRequest(region: region, id: id), on: machine)
  }

  /// The region's compute hosts, with their capacity and last heartbeat.
  public static func hosts(region: String? = nil, on machine: String? = nil) throws -> [HSRACSHost] {
    try call("hosts.list", HSRACSRequest(region: region), on: machine)
  }
}

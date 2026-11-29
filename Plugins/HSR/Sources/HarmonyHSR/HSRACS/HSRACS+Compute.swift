// Part of the App's declared script API (PLUGIN_ARCHITECTURE.md, Script
// interfaces): `hsr-package --script-api` extracts the `HSRACS` module's
// interface from it, and the App's plugin shares its types.

/// Virtual machines and the hosts that run them.
extension HSRACS {
  /// The region's instances, optionally only one project's or those in one
  /// desired `state` (`running`, `stopped`, …).
  public static func instances(
    project: String? = nil, state: String? = nil, region: String? = nil, on machine: String? = nil
  ) throws -> [HSRACSInstance] {
    try call("instances.list", HSRACSRequest(region: region, project: project, state: state), on: machine)
  }

  /// One instance, with its desired and reported state.
  public static func instance(_ id: String, region: String? = nil, on machine: String? = nil) throws -> HSRACSInstance {
    try call("instances.get", HSRACSRequest(region: region, id: id), on: machine)
  }

  /// Launches an instance in `project`: from `image`, sized by
  /// `instanceType` or by `cpus`, `memoryMib` and `bootGib`, optionally in a
  /// `network` and `subnet`. Answers it while it is still provisioning.
  public static func launchInstance(
    name: String, project: String, image: String? = nil, instanceType: String? = nil, cpus: Int? = nil,
    memoryMib: Int? = nil, bootGib: Int? = nil, network: String? = nil, subnet: String? = nil,
    userData: String? = nil, tags: [String: String]? = nil, region: String? = nil, on machine: String? = nil
  ) throws -> HSRACSInstance {
    try call(
      "instances.launch",
      HSRACSRequest(
        region: region, project: project, name: name, image: image, instanceType: instanceType, cpus: cpus,
        memoryMib: memoryMib, bootGib: bootGib, network: network, subnet: subnet, userData: userData, tags: tags),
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

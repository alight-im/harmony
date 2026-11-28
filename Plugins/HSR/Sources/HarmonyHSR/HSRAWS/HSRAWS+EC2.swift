// Part of the `HSRAWS` script module: in a Work script its folder is one
// module, imported once its tools are loaded (PLUGIN_ARCHITECTURE.md,
// Tool discovery).

/// EC2: instances, VPCs, subnets and security groups.
extension HSRAWS {
  /// EC2 instances, optionally only `ids`, those in `states` (`running`,
  /// `stopped`, …) or those whose `Name` tag is `name` (`*` wildcards work).
  public static func instances(
    ids: [String] = [], states: [String] = [], name: String? = nil, region: String? = nil,
    profile: String? = nil, on machine: String? = nil
  ) throws -> [HSRAWSInstance] {
    try call(
      "ec2.instances", HSRAWSRequest(region: region, profile: profile, ids: ids, states: states, name: name),
      on: machine)
  }

  /// Launches `count` instances of `imageId` as `instanceType`, named
  /// `name`, optionally in `subnetId` with `securityGroupIds` and `keyName`.
  /// `userData` goes on standard input.
  public static func runInstances(
    imageId: String, instanceType: String, name: String? = nil, count: Int = 1, subnetId: String? = nil,
    securityGroupIds: [String] = [], keyName: String? = nil, userData: String? = nil, region: String? = nil,
    profile: String? = nil, on machine: String? = nil
  ) throws -> [HSRAWSInstance] {
    try call(
      "ec2.run",
      HSRAWSRequest(
        region: region, profile: profile, name: name, imageId: imageId, instanceType: instanceType, count: count,
        subnetId: subnetId, securityGroupIds: securityGroupIds, keyName: keyName, userData: userData),
      on: machine)
  }

  /// Starts stopped instances.
  public static func startInstances(
    _ ids: [String], region: String? = nil, profile: String? = nil, on machine: String? = nil
  ) throws -> [HSRAWSInstanceStateChange] {
    try call("ec2.start", HSRAWSRequest(region: region, profile: profile, ids: ids), on: machine)
  }

  /// Stops running instances; `force` skips the guest's clean shutdown.
  public static func stopInstances(
    _ ids: [String], force: Bool = false, region: String? = nil, profile: String? = nil, on machine: String? = nil
  ) throws -> [HSRAWSInstanceStateChange] {
    try call("ec2.stop", HSRAWSRequest(region: region, profile: profile, ids: ids, force: force), on: machine)
  }

  /// Terminates instances for good. Destructive: their instance-store and
  /// delete-on-termination volumes are lost.
  public static func terminateInstances(
    _ ids: [String], region: String? = nil, profile: String? = nil, on machine: String? = nil
  ) throws -> [HSRAWSInstanceStateChange] {
    try call("ec2.terminate", HSRAWSRequest(region: region, profile: profile, ids: ids), on: machine)
  }

  /// The region's VPCs.
  public static func vpcs(region: String? = nil, profile: String? = nil, on machine: String? = nil) throws -> [HSRAWSVPC] {
    try call("ec2.vpcs", HSRAWSRequest(region: region, profile: profile), on: machine)
  }

  /// The region's subnets, optionally only one VPC's.
  public static func subnets(
    vpcId: String? = nil, region: String? = nil, profile: String? = nil, on machine: String? = nil
  ) throws -> [HSRAWSSubnet] {
    try call("ec2.subnets", HSRAWSRequest(region: region, profile: profile, vpcId: vpcId), on: machine)
  }

  /// The region's security groups with their rules, optionally only one VPC's.
  public static func securityGroups(
    vpcId: String? = nil, region: String? = nil, profile: String? = nil, on machine: String? = nil
  ) throws -> [HSRAWSSecurityGroup] {
    try call("ec2.securityGroups", HSRAWSRequest(region: region, profile: profile, vpcId: vpcId), on: machine)
  }
}

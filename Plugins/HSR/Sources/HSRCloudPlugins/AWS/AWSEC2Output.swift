import HarmonyHSR

/// What `aws ec2` answers, as far as the plugin reads it.
enum AWSEC2Output {
  struct Name: Decodable { var name: String? }
  struct Tag: Decodable { var key: String; var value: String }
  struct Placement: Decodable { var availabilityZone: String? }
  struct IPv6Address: Decodable { var ipv6Address: String }
  struct NetworkInterface: Decodable { var ipv6Addresses: [IPv6Address]? }
  struct GroupReference: Decodable { var groupId: String? }
  struct IPv6Association: Decodable { var ipv6CidrBlock: String? }

  struct Instance: Decodable {
    var instanceId: String
    var instanceType: String?
    var imageId: String?
    var launchTime: String?
    var placement: Placement?
    var privateIpAddress: String?
    var publicIpAddress: String?
    var networkInterfaces: [NetworkInterface]?
    var vpcId: String?
    var subnetId: String?
    var keyName: String?
    var securityGroups: [GroupReference]?
    var state: Name?
    var tags: [Tag]?

    var record: HSRAWSInstance {
      let tags = AWSEC2Output.tags(self.tags)
      return HSRAWSInstance(
        id: instanceId, name: tags["Name"], state: state?.name ?? "unknown", type: instanceType, imageId: imageId,
        launchTime: launchTime, availabilityZone: placement?.availabilityZone, privateIp: privateIpAddress,
        publicIp: publicIpAddress,
        ipv6Addresses: (networkInterfaces ?? []).flatMap { ($0.ipv6Addresses ?? []).map(\.ipv6Address) },
        vpcId: vpcId, subnetId: subnetId, keyName: keyName,
        securityGroupIds: (securityGroups ?? []).compactMap(\.groupId), tags: tags)
    }
  }

  struct Reservation: Decodable { var instances: [Instance]? }
  struct DescribeInstances: Decodable { var reservations: [Reservation]? }
  struct RunInstances: Decodable { var instances: [Instance]? }

  struct StateChange: Decodable {
    var instanceId: String
    var currentState: Name?
    var previousState: Name?

    var record: HSRAWSInstanceStateChange {
      HSRAWSInstanceStateChange(
        id: instanceId, previousState: previousState?.name ?? "unknown", currentState: currentState?.name ?? "unknown")
    }
  }

  struct StateChanges: Decodable {
    var startingInstances: [StateChange]?
    var stoppingInstances: [StateChange]?
    var terminatingInstances: [StateChange]?
    var all: [StateChange] { (startingInstances ?? []) + (stoppingInstances ?? []) + (terminatingInstances ?? []) }
  }

  struct VPC: Decodable {
    var vpcId: String
    var cidrBlock: String?
    var ipv6CidrBlockAssociationSet: [IPv6Association]?
    var isDefault: Bool?
    var state: String?
    var tags: [Tag]?

    var record: HSRAWSVPC {
      HSRAWSVPC(
        id: vpcId, name: AWSEC2Output.tags(tags)["Name"], cidrBlock: cidrBlock,
        ipv6CidrBlocks: (ipv6CidrBlockAssociationSet ?? []).compactMap(\.ipv6CidrBlock), isDefault: isDefault ?? false,
        state: state)
    }
  }

  struct DescribeVPCs: Decodable { var vpcs: [VPC]? }

  struct Subnet: Decodable {
    var subnetId: String
    var vpcId: String
    var cidrBlock: String?
    var ipv6CidrBlockAssociationSet: [IPv6Association]?
    var availabilityZone: String?
    var availableIpAddressCount: Int?
    var tags: [Tag]?

    var record: HSRAWSSubnet {
      HSRAWSSubnet(
        id: subnetId, name: AWSEC2Output.tags(tags)["Name"], vpcId: vpcId, cidrBlock: cidrBlock,
        ipv6CidrBlocks: (ipv6CidrBlockAssociationSet ?? []).compactMap(\.ipv6CidrBlock),
        availabilityZone: availabilityZone, availableIpAddressCount: availableIpAddressCount)
    }
  }

  struct DescribeSubnets: Decodable { var subnets: [Subnet]? }

  struct IPv4Range: Decodable { var cidrIp: String? }
  struct IPv6Range: Decodable { var cidrIpv6: String? }

  struct Permission: Decodable {
    var ipProtocol: String
    var fromPort: Int?
    var toPort: Int?
    var ipRanges: [IPv4Range]?
    var ipv6Ranges: [IPv6Range]?
    var userIdGroupPairs: [GroupReference]?

    var record: HSRAWSPermission {
      HSRAWSPermission(
        ipProtocol: ipProtocol, fromPort: fromPort, toPort: toPort, cidrs: (ipRanges ?? []).compactMap(\.cidrIp),
        ipv6Cidrs: (ipv6Ranges ?? []).compactMap(\.cidrIpv6), groupIds: (userIdGroupPairs ?? []).compactMap(\.groupId))
    }
  }

  struct SecurityGroup: Decodable {
    var groupId: String
    var groupName: String
    var description: String?
    var vpcId: String?
    var ipPermissions: [Permission]?
    var ipPermissionsEgress: [Permission]?

    var record: HSRAWSSecurityGroup {
      HSRAWSSecurityGroup(
        id: groupId, name: groupName, description: description, vpcId: vpcId,
        inbound: (ipPermissions ?? []).map(\.record), outbound: (ipPermissionsEgress ?? []).map(\.record))
    }
  }

  struct DescribeSecurityGroups: Decodable { var securityGroups: [SecurityGroup]? }

  /// EC2's `[{Key, Value}]` tags as a dictionary.
  static func tags(_ tags: [Tag]?) -> [String: String] {
    Dictionary((tags ?? []).map { ($0.key, $0.value) }, uniquingKeysWith: { _, last in last })
  }
}

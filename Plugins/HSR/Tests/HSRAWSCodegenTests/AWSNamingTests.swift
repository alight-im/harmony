import Testing
@testable import HSRAWSCodegen

@Suite("AWS naming")
struct AWSNamingTests {
  @Test func splitsWireNamesIntoWords() {
    #expect(AWSNaming.words("DBInstanceIdentifier") == ["DB", "Instance", "Identifier"])
    #expect(AWSNaming.words("InstanceIds") == ["Instance", "Ids"])
    #expect(AWSNaming.words("logGroupName") == ["log", "Group", "Name"])
    #expect(AWSNaming.words("GatewayARNs") == ["Gateway", "ARNs"])
    #expect(AWSNaming.words("Ipv6CidrBlock") == ["Ipv6", "Cidr", "Block"])
    #expect(AWSNaming.words("ListObjectsV2") == ["List", "Objects", "V2"])
  }

  @Test func writesSwiftNamesWithAcronymsInOneCase() {
    #expect(AWSNaming.lowerCamel(AWSNaming.words("InstanceIds")) == "instanceIDs")
    #expect(AWSNaming.lowerCamel(AWSNaming.words("VpcId")) == "vpcID")
    #expect(AWSNaming.lowerCamel(AWSNaming.words("RoleArn")) == "roleARN")
    #expect(AWSNaming.lowerCamel(AWSNaming.words("Ipv6CidrBlock")) == "ipv6CIDRBlock")
    #expect(AWSNaming.lowerCamel(AWSNaming.words("t2.micro")) == "t2Micro")
    #expect(AWSNaming.upperCamel(AWSNaming.words("IamInstanceProfile")) == "IAMInstanceProfile")
    #expect(AWSNaming.upperCamel(AWSNaming.words("CloudWatch Logs")) == "CloudWatchLogs")
  }

  @Test func escapesKeywords() {
    #expect(AWSNaming.identifier("default") == "`default`")
    #expect(AWSNaming.identifier("protocol") == "`protocol`")
    #expect(AWSNaming.identifier("name") == "name")
  }
}

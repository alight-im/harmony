import HSRAWSCatalog
import Testing
@testable import HSRAWSCodegen

@Suite("AWS service plans from the pinned models")
struct AWSServicePlannerTests {
  @Test func ec2DropsDescribeAndPagesInstancesNotReservations() throws {
    let plan = try PinnedAWSModels.plan("ec2")
    #expect(plan.typeName == "EC2")
    #expect(plan.cliName == "ec2")
    let instances = try #require(plan.operations.first { $0.awsName == "DescribeInstances" })
    #expect(instances.functionName == "instances")
    guard case .paginatedItems(let element, _, let items) = instances.result else {
      Issue.record("DescribeInstances should page its instances: \(instances.result)")
      return
    }
    #expect(element == .named("Instance"))
    #expect(items.contains("flatMap"))
    #expect(!instances.parameters.contains { $0.member.wireName == "NextToken" || $0.member.wireName == "MaxResults" })
    let filters = try #require(instances.parameters.first { $0.member.wireName == "Filters" })
    #expect(filters.member.type == .list(.named("Filter")))
    let ids = try #require(instances.parameters.first { $0.member.wireName == "InstanceIds" })
    #expect(ids.member.type == .list(.named("InstanceID")))
  }

  @Test func ec2MarksTerminateDestructiveAndNotStop() throws {
    let plan = try PinnedAWSModels.plan("ec2")
    let terminate = try #require(plan.operations.first { $0.awsName == "TerminateInstances" })
    let stop = try #require(plan.operations.first { $0.awsName == "StopInstances" })
    #expect(terminate.isDestructive)
    #expect(!stop.isDestructive)
    #expect(stop.parameters.first?.isUnlabeled == true)
    let launch = try #require(plan.operations.first { $0.awsName == "RunInstances" })
    #expect(launch.functionName == "launchInstances")
    #expect(launch.parameters.first { $0.member.wireName == "MaxCount" }?.defaultValue == "1")
  }

  @Test func ec2InstancesHaveAHandleThatStopsAndWaits() throws {
    let plan = try PinnedAWSModels.plan("ec2")
    let instance = try #require(plan.resources.first { $0.name == "Instance" })
    #expect(instance.accessor == "instance")
    #expect(instance.identifierType == .named("InstanceID"))
    #expect(instance.methods.contains { $0.name == "stop" && $0.identifierIsList })
    #expect(instance.conditions.contains { $0.name == "running" })
  }

  @Test func ec2TagsAreAListAsAWSSpellsThemAndEnumsAreOpen() throws {
    let plan = try PinnedAWSModels.plan("ec2")
    let instance = try #require(plan.types.first { $0.name == "Instance" })
    guard case .structure(let members) = instance.kind else {
      Issue.record("Instance is not a structure")
      return
    }
    #expect(members.first { $0.wireName == "Tags" }?.type == .list(.named("Tag")))
    #expect(members.allSatisfy { $0.isOptional })
    let instanceType = try #require(plan.types.first { $0.name == "InstanceType" })
    guard case .enumeration(let cases) = instanceType.kind else {
      Issue.record("InstanceType is not an enumeration")
      return
    }
    #expect(cases.contains { $0.name == "t2Micro" && $0.rawValue == "t2.micro" })
  }

  @Test func s3StreamsObjectBodiesThroughFiles() throws {
    let plan = try PinnedAWSModels.plan("s3")
    #expect(plan.cliName == "s3api")
    let get = try #require(plan.operations.first { $0.awsName == "GetObject" })
    #expect(get.functionName == "download")
    #expect(get.downloads)
    let put = try #require(plan.operations.first { $0.awsName == "PutObject" })
    #expect(put.uploadArgument == "--body")
    #expect(!put.parameters.contains { $0.member.wireName == "Body" })
    let bucket = try #require(plan.resources.first { $0.name == "Bucket" })
    #expect(bucket.accessor == "bucket")
    #expect(bucket.identifierType == .string)
    #expect(bucket.methods.contains { $0.name == "objects" })
    #expect(bucket.methods.contains { $0.name == "delete" && $0.operation.isDestructive })
  }

  @Test func unionsBecomeEnumsAndCyclesAreIndirect() throws {
    let iam = try PinnedAWSModels.plan("iam")
    let union = try #require(iam.types.first { $0.name == "PolicyIdentifier" })
    guard case .union(let cases) = union.kind else {
      Issue.record("PolicyIdentifier is not a union")
      return
    }
    #expect(!cases.isEmpty)
    let waf = try #require(try PinnedAWSModels.plan("wafv2").types.first { $0.name == "NotStatement" })
    guard case .structure(let members) = waf.kind else {
      Issue.record("NotStatement is not a structure")
      return
    }
    #expect(members.first { $0.wireName == "Statement" }?.storage == .indirect)
  }

  @Test func cliNamesComeFromTheCLIsOwnTable() throws {
    let plan = try PinnedAWSModels.plan("socialmessaging")
    let flow = try #require(plan.operations.first { $0.awsName == "CreateWhatsAppFlow" })
    #expect(flow.cliName == "create-whatsapp-flow")
    #expect(flow.functionName == "createWhatsAppFlow")
  }
}

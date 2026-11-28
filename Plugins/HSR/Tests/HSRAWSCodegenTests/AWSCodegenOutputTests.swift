import HSRAWSCatalog
import Testing
@testable import HSRAWSCodegen

@Suite("Generated AWS modules and tools")
struct AWSCodegenOutputTests {
  @Test func ec2ModuleDeclaresTypedCallsAndOneToolPerOperation() throws {
    let module = try PinnedAWSModels.module("ec2")
    #expect(module.name == "HSRAWSEC2")
    let operations = try #require(module.files.first { $0.name == "EC2+Operations.swift" }?.source)
    #expect(operations.contains("public func stopInstances(_ instanceIDs: [InstanceID]"))
    #expect(operations.contains("public func terminateInstances(_ instanceIDs: [InstanceID]"))
    #expect(operations.contains("confirmed: Bool) async throws -> [InstanceStateChange]"))
    #expect(operations.contains("-> AWSPaginated<Instance>"))
    #expect(module.tools.count == module.operationCount + module.waiterCount)
    let stop = try #require(module.tools.first { $0.name == "EC2.stopInstances" })
    #expect(operations.contains("public " + stop.header))
    #expect(stop.cliOperation == "stop-instances")
    #expect(stop.description.contains("import HSRAWSEC2"))
    #expect(stop.description.contains("ec2.instance(…).stop(…)"))
    let terminate = try #require(module.tools.first { $0.name == "EC2.terminateInstances" })
    #expect(terminate.isDestructive)
    #expect(terminate.description.hasPrefix("Destructive"))
    let resources = try #require(module.files.first { $0.name == "EC2+Resources.swift" }?.source)
    #expect(resources.contains("public func waitUntil(_ condition: InstanceCondition) async throws"))
  }

  @Test func s3ModuleAddsTransfersToBuckets() throws {
    let module = try PinnedAWSModels.module("s3")
    let extras = try #require(module.files.first { $0.name == "S3+Extras.swift" }?.source)
    #expect(extras.contains("public func upload(_ file: String, to key: String) async throws"))
    let operations = try #require(module.files.first { $0.name == "S3+Operations.swift" }?.source)
    #expect(operations.contains("to destination: String"))
    #expect(operations.contains("upload: AWSUpload(argument: \"--body\", file: source)"))
  }

  @Test func destructiveVerbsAreRecognized() {
    #expect(AWSOperationSafety.isDestructive(cliOperation: "terminate-instances"))
    #expect(AWSOperationSafety.isDestructive(cliOperation: "batch-delete-attributes"))
    #expect(AWSOperationSafety.isDestructive(cliOperation: "schedule-key-deletion"))
    #expect(!AWSOperationSafety.isDestructive(cliOperation: "describe-instances"))
    #expect(!AWSOperationSafety.isDestructive(cliOperation: "stop-instances"))
  }
}

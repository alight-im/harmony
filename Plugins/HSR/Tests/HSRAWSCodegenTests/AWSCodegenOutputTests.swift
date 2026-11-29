import HSRAWSCatalog
import HSRAppPackage
import Testing
@testable import HSRAWSCodegen

/// The AWS App's script interface as the generator writes it, as data: one
/// group per service, every function one plugin call (PLUGIN_ARCHITECTURE.md,
/// Harmony's Apps, AWS).
@Suite("Generated AWS script interface")
struct AWSCodegenOutputTests {
  @Test func ec2IsAGroupOfPluginCalls() throws {
    let service = try PinnedAWSModels.service("ec2")
    #expect(service.group.name == "EC2")
    let interface = AWSCodegen.interface(module: "HSRAWS", services: [service])
    try HSRScriptInterfaceRules.validate(interface)
    let stop = try #require(service.functions.first { $0.name == "stopInstances" })
    #expect(stop.group == "EC2")
    #expect(stop.parameters.first?.label == "_")
    #expect(stop.parameters.first?.type == "[InstanceID]")
    let terminate = try #require(service.functions.first { $0.name == "terminateInstances" })
    #expect(terminate.operation == "ec2 terminate-instances")
    #expect(terminate.returns == "EC2.TerminateInstancesResult")
    #expect(terminate.request.hasSuffix("hsrRegion: region, hsrProfile: profile, hsrConfirmed: confirmed)"))
    #expect(terminate.description.hasPrefix("Destructive"))
    #expect(service.functions.contains { $0.operation == "ec2 wait instance-running" })
    #expect(service.functions.contains { $0.parameters.contains { $0.name == "maxItems" } })
    let input = try #require(service.types.first { $0.name == "EC2.TerminateInstancesRequest" })
    guard case .structure(let fields) = input.kind else {
      Issue.record("the input is not a structure")
      return
    }
    #expect(fields.contains { $0.name == "hsrRegion" && $0.key == "hsr.region" })
  }

  @Test func s3StreamsFilesThroughSettings() throws {
    let service = try PinnedAWSModels.service("s3")
    let put = try #require(service.functions.first { $0.operation == "s3api put-object" })
    #expect(put.parameters.contains { $0.label == "from" && $0.name == "source" })
    #expect(put.request.contains(#"hsrUpload: source, hsrUploadArgument: "--body""#))
    let get = try #require(service.functions.first { $0.operation == "s3api get-object" })
    #expect(get.parameters.contains { $0.label == "to" && $0.name == "destination" })
  }

  @Test func destructiveVerbsAreRecognized() {
    #expect(AWSOperationSafety.isDestructive(cliOperation: "terminate-instances"))
    #expect(AWSOperationSafety.isDestructive(cliOperation: "batch-delete-attributes"))
    #expect(AWSOperationSafety.isDestructive(cliOperation: "schedule-key-deletion"))
    #expect(!AWSOperationSafety.isDestructive(cliOperation: "describe-instances"))
    #expect(!AWSOperationSafety.isDestructive(cliOperation: "stop-instances"))
  }
}

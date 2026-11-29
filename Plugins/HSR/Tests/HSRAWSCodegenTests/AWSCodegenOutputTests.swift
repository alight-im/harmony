import HSRAWSCatalog
import Testing
@testable import HSRAWSCodegen

/// The AWS App's declared script API as the generator writes it: one group
/// per service, every function one plugin call (PLUGIN_ARCHITECTURE.md,
/// Harmony's Apps, AWS).
@Suite("Generated AWS script API")
struct AWSCodegenOutputTests {
  @Test func ec2IsAGroupOfPluginCalls() throws {
    let service = try PinnedAWSModels.service("ec2")
    #expect(service.file.name == "EC2.swift")
    let source = service.file.source
    #expect(source.contains("public enum EC2: HSRToolGroup {}"))
    #expect(source.contains("public static func stopInstances(_ instanceIDs: [InstanceID]"))
    #expect(source.contains(#"operation: "ec2 terminate-instances""#))
    #expect(source.contains("confirmed: Bool, region: String? = nil, profile: String? = nil, on machine: String? = nil) throws -> EC2.TerminateInstancesResult"))
    #expect(source.contains("hsrRegion: region, hsrProfile: profile, hsrConfirmed: confirmed), on: machine"))
    #expect(source.contains("maxItems: Int? = nil"))
    #expect(source.contains(#"case hsrRegion = "hsr.region""#))
    #expect(source.contains(#"operation: "ec2 wait instance-running""#))
    #expect(!source.contains("AWSPaginated"))
  }

  @Test func s3StreamsFilesThroughSettings() throws {
    let source = try PinnedAWSModels.service("s3").file.source
    #expect(source.contains("to destination: String"))
    #expect(source.contains(#"hsrUpload: source, hsrUploadArgument: "--body""#))
  }

  @Test func destructiveVerbsAreRecognized() {
    #expect(AWSOperationSafety.isDestructive(cliOperation: "terminate-instances"))
    #expect(AWSOperationSafety.isDestructive(cliOperation: "batch-delete-attributes"))
    #expect(AWSOperationSafety.isDestructive(cliOperation: "schedule-key-deletion"))
    #expect(!AWSOperationSafety.isDestructive(cliOperation: "describe-instances"))
    #expect(!AWSOperationSafety.isDestructive(cliOperation: "stop-instances"))
  }
}

import HSRAWSCatalog
import HSRAppPackage
import Testing
@testable import HSRAWSCodegen

/// The AWS App's script interface as the generator writes it, as data: one
/// group per service, every function one plugin call (PLUGIN_ARCHITECTURE.md,
/// Harmony's Apps, AWS).
@Suite("Generated AWS script interface")
struct AWSCodegenOutputTests {
  @Test func everyPinnedServiceHasAValidInterface() throws {
    let store = try PinnedAWSModels.store()
    let generator = AWSCodegen(store: store)
    var groups: Set<String> = []
    for name in try store.serviceNames() {
      let service = try generator.service(name)
      #expect(groups.insert(service.group.name).inserted, "duplicate group \(service.group.name) from \(name)")
      let interface = AWSCodegen.interface(module: "HSRAWS", services: [service])
      try HSRScriptInterfaceRules.validate(interface)
      for function in service.functions {
        let names = function.parameters.map(\.name)
        #expect(Set(names).count == names.count, "\(name): duplicate parameters in \(function.header)")
      }
    }
  }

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
    #expect(terminate.request == "request.instanceIDs(instanceIDs).hsrConfirmed(confirmed)")
    #expect(terminate.header.contains("(_ instanceIDs: [InstanceID], confirmed: Bool, _ request: EC2.TerminateInstancesRequest = .init())"))
    #expect(terminate.description.hasPrefix("Destructive"))
    let waiter = try #require(service.functions.first { $0.operation == "ec2 wait instance-running" })
    #expect(waiter.request.hasPrefix("request.hsrTimeoutSeconds("))
    let input = try #require(service.types.first { $0.name == "EC2.TerminateInstancesRequest" })
    guard case .request(let fields) = input.kind else {
      Issue.record("the input is not a request: \(input.kind)")
      return
    }
    #expect(fields.contains { $0.name == "region" && $0.key == "hsr.region" && $0.defaultValue == "nil" })
    #expect(fields.contains { $0.name == "hsrConfirmed" && $0.key == "hsr.confirmed" })
    #expect(fields.contains { $0.name == "instanceIDs" && $0.type == "[InstanceID]?" && $0.key == "InstanceIds" })
    // Every function keeps to the order-free limit: at most two options.
    for function in service.functions {
      #expect(function.parameters.count(where: { $0.defaultValue != nil && $0.name != "machine" }) <= 1, "\(function.name)")
    }
    // A required member with an override default is a defaulted field, not a parameter.
    let launch = try #require(service.functions.first { $0.operation == "ec2 run-instances" })
    #expect(!launch.parameters.contains { $0.name == "maxCount" })
    let launchInput = try #require(service.types.first { $0.name == "EC2.RunInstancesRequest" })
    guard case .request(let launchFields) = launchInput.kind else {
      Issue.record("RunInstancesRequest is not a request")
      return
    }
    #expect(launchFields.contains { $0.name == "maxCount" && $0.type == "Int" && $0.defaultValue == "1" })
  }

  /// `aws lightsail get-instances` through the App: no required member,
  /// one request with the region and the pagination bound.
  @Test func lightsailInstancesTakeOneRequest() throws {
    let service = try PinnedAWSModels.service("lightsail")
    let interface = AWSCodegen.interface(module: "HSRAWS", services: [service])
    try HSRScriptInterfaceRules.validate(interface)
    let instances = try #require(service.functions.first { $0.operation == "lightsail get-instances" })
    #expect(instances.parameters.map(\.name) == ["request", "machine"])
    #expect(instances.request == "request")
    let type = try #require(instances.parameters.first?.type)
    let input = try #require(service.types.first { $0.name == type })
    guard case .request(let fields) = input.kind else {
      Issue.record("\(type) is not a request")
      return
    }
    #expect(fields.map(\.name).contains("region"))
    #expect(fields.map(\.name).contains("maxItems"))
  }

  @Test func aRequiredRequestMemberDoesNotShadowTheRequestParameter() throws {
    let service = try PinnedAWSModels.service("amplifyuibuilder")
    let operation = try #require(service.functions.first { $0.operation == "amplifyuibuilder exchange-code-for-token" })
    #expect(operation.parameters.map(\.name) == ["provider", "requestValue", "request", "machine"])
    #expect(operation.request == "request.provider(provider).request(requestValue)")
  }

  @Test func s3StreamsFilesThroughSettings() throws {
    let service = try PinnedAWSModels.service("s3")
    let put = try #require(service.functions.first { $0.operation == "s3api put-object" })
    #expect(put.parameters.contains { $0.label == "from" && $0.name == "source" })
    #expect(put.request.contains(#".hsrUpload(source).hsrUploadArgument("--body")"#))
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

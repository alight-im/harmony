import Foundation
import HSRAppPackage
import HSRScriptInterfaceExtraction
import Testing

@testable import HarmonyHSR

@Suite("Alight Build through an ABS outpost")
struct OutpostBuildTests {
  private let runtime = String(repeating: "ab", count: 32)

  @Test func installedModuleCanConstructTheWireRequest() throws {
    let package = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent()
    let script = package.appending(path: "Sources/HarmonyHSR/HSRAlightBuild/HSRAlightBuild.swift")
    let interface = try ScriptInterfaceExtractor(app: "alight-build", module: "HSRAlightBuild")
      .extract(sources: [(script.path, try String(contentsOf: script, encoding: .utf8))]).interface
    let generated = HSRScriptModuleSource(interface: interface).source
    try HSRScriptInterfaceRules.validateForPackaging(interface)
    #expect(generated.contains("public struct HSRBuildOutpost"))
    #expect(generated.contains("public struct HSRAlightTestRequest"))
    #expect(interface.functions.contains { $0.operation == "test" && $0.request.contains("packages: request.packages") })
    #expect(interface.functions.contains { $0.operation == "build" && $0.request.contains("additionalApps: additionalApps") })
    for operation in ["build", "install"] {
      let action = try #require(interface.functions.first { $0.operation == operation })
      #expect(action.request.contains("outpost: request.outpost"))
      #expect(!action.request.contains(".wire("))
    }
  }

  @Test func multipleBuildsMakeOneNamedInvocation() throws {
    let recorded = try HSRCallRecorder.call {
      try HSRAlightBuild.build("aven", additionalApps: ["alight-maps"])
    }
    let host = try HSRWire.decode(HSRHostRequest.self, from: recorded.request)
    let input = try HSRWire.decode(HSRAlightBuildRequest.self, from: host.payload)
    let invocation = try AlightBuildInvocation.make(operation: host.operation, request: input)
    #expect(invocation.arguments == ["build", "aven", "alight-maps"])
    #expect(throws: HSRToolError.self) {
      try AlightBuildInvocation.make(operation: "install", request: input)
    }
    #expect(throws: HSRToolError.self) {
      try AlightBuildInvocation.make(operation: "build", request: .init(app: "aven", additionalApps: ["--ipa"]))
    }
  }

  @Test func focusedTestsMakeOneNamedInvocation() throws {
    var request = HSRAlightBuild.Test()
    request.apps = ["aven", "alight-maps"]
    request.packages = ["swift-packages/one", "swift-packages/two"]
    request.outpost = "builder.mesh"
    request.platform = "ios"
    request.jobs = 3
    request.includeGraphEdits = true
    let recorded = try HSRCallRecorder.call {
      try HSRAlightBuild.test(request, filter: "Inbox|Lookup/byID", on: "client")
    }
    let host = try HSRWire.decode(HSRHostRequest.self, from: recorded.request)
    #expect(host.operation == "test")
    #expect(recorded.machine == "client")
    let input = try HSRWire.decode(HSRAlightTestRequest.self, from: host.payload)
    let invocation = try AlightBuildInvocation.test(input)
    #expect(invocation.arguments == [
      "test", "aven", "alight-maps", "--package", "swift-packages/one", "--package", "swift-packages/two",
      "--platform", "ios", "--filter", "Inbox|Lookup/byID", "--outpost", "builder.mesh", "--jobs", "3",
      "--include-graph-edits",
    ])
  }

  @Test func invalidTestsCannotBecomeCommands() {
    for request in [
      HSRAlightTestRequest(filter: "Inbox", outpost: "builder.mesh"),
      HSRAlightTestRequest(apps: ["--jobs"], filter: "Inbox", outpost: "builder.mesh"),
      HSRAlightTestRequest(apps: ["aven"], filter: ".*", outpost: "builder.mesh"),
      HSRAlightTestRequest(apps: ["aven"], filter: "Inbox|", outpost: "builder.mesh"),
      HSRAlightTestRequest(packages: ["../other"], filter: "Inbox", outpost: "builder.mesh"),
      HSRAlightTestRequest(packages: ["apps/aven"], filter: "Inbox", outpost: "localhost"),
    ] {
      #expect(throws: HSRToolError.self) { try AlightBuildInvocation.test(request) }
    }
  }

  @Test(arguments: [false, true])
  func machineAndCompilerAreIndependent(includeEdits: Bool) throws {
    var options = HSRAlightBuild.Build()
    options.platform = "ios"
    options.ipa = true
    options.scratchPath = "../IPA Builds"
    options.jobs = 3
    options.outpost = HSRBuildOutpost(
      host: "compiler.mesh", runtime: runtime, includeGraphEdits: includeEdits)
    let recorded = try HSRCallRecorder.call {
      try HSRAlightBuild.build("aven", options, on: "packager")
    }
    let host = try HSRWire.decode(HSRHostRequest.self, from: recorded.request)
    let input = try HSRWire.decode(HSRAlightBuildRequest.self, from: host.payload)
    let invocation = try AlightBuildInvocation.make(operation: host.operation, request: input)
    #expect(recorded.machine == "packager")
    #expect(
      invocation.arguments == [
        "build", "aven", "--platform", "ios", "--ipa", "--scratch-path", "../IPA Builds",
        "--jobs", "3", "--outpost", "compiler.mesh", "--runtime", runtime,
      ] + (includeEdits ? ["--include-graph-edits"] : []))
  }

  @Test func invalidOutpostSelectionsNeverBecomeLocalBuilds() throws {
    let peer = HSRBuildOutpost(host: "compiler.mesh", runtime: runtime)
    #expect(!peer.includeGraphEdits)
    let valid = HSRAlightBuildRequest(
      app: "aven", platform: "ios", scratchPath: "../build", outpost: peer)
    #expect(throws: HSRToolError.self) {
      try AlightBuildInvocation.make(operation: "install", request: valid)
    }
    for invalid in [
      HSRAlightBuildRequest(app: "aven", platform: "mac", scratchPath: "../build", outpost: peer),
      HSRAlightBuildRequest(
        app: "aven", platform: "ios", scratchPath: "../build", jobs: 5, outpost: peer),
      HSRAlightBuildRequest(
        app: "aven", platform: "ios", scratchPath: "../build",
        outpost: .init(host: "localhost", runtime: runtime)),
      HSRAlightBuildRequest(
        app: "aven", platform: "ios", scratchPath: "../build",
        outpost: .init(host: "compiler.mesh", runtime: "--include-graph-edits")),
    ] {
      #expect(throws: HSRToolError.self) {
        try AlightBuildInvocation.make(operation: "build", request: invalid)
      }
    }
  }

  @Test func omittingPinsUsesTheConfiguredPool() throws {
    let request = HSRAlightBuildRequest(app: "aven", platform: "ios", outpost: .init())
    let build = try AlightBuildInvocation.make(operation: "build", request: request)
    #expect(build.arguments == ["build", "aven", "--platform", "ios"])
    let tests = try AlightBuildInvocation.test(.init(apps: ["aven"], filter: "Inbox"))
    #expect(tests.arguments == ["test", "aven", "--filter", "Inbox", "--jobs", "2"])
    let pinned = HSRAlightBuildRequest(app: "aven", outpost: .init(runtime: runtime))
    let result = try AlightBuildInvocation.make(operation: "build", request: pinned)
    #expect(result.arguments == ["build", "aven", "--runtime", runtime])
  }
}

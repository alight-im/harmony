import Foundation
@testable import HarmonyHSR
import Testing

extension KCodeOutpostTests {
  @Test func forwardedProjectMethodsRequireTheReceivingWorkFolder() throws {
    let listing = try HSRWire.encode(["alight-list"])
    var test = HSRKCode.ABSWorkflow()
    test.name = "alight-test"
    test.arguments = ["--filter=ClockTests", "--", "alight-clock"]
    let testing = try HSRWire.encode(test)
    for (operation, payload) in [("workflow", listing), ("absWorkflow", testing)] {
      let request = try HSRRemoteCall.request(plugin: "kcode", operation: operation, payload: payload,
                                              appID: nil, on: "builder.mesh")
      #expect(try KCodeWork.needsFolder(request))
      let unrelated = try HSRRemoteCall.request(plugin: "other", operation: operation, payload: payload,
                                                appID: nil, on: "builder.mesh")
      #expect(try !KCodeWork.needsFolder(unrelated))
    }
  }

  @Test func deviceDataUsesTheSelectedWorkRootAndReturnsOnlyTheDigest() async throws {
    let digest = String(repeating: "c", count: 64)
    let work = KCodeWork { bytes in
      let request = try HSRWire.decode(HSRHostRequest.self, from: bytes)
      #expect(request.operation == "prepareDeviceData")
      #expect(try KCodeWork.needsFolder(bytes))
      return try HSRWire.encode(HSRHostResponse.success(HSRCommandResult(exitCode: 0, output: "\(digest)\tdevice-ios\n")))
    }
    var selection = HSRKCode.PrepareDeviceData()
    selection.outpost = "builder.mesh"
    selection.digest = String(repeating: "b", count: 64)
    selection.confirmed = true
    #expect(try await work.prepareDeviceData(selection) == digest)
    selection.digest = digest
    await #expect(throws: HSRToolError.self) { try await work.prepareDeviceData(selection) }
  }

  @Test func mobileBuildsUseTheSamePluginAndWorkFolderAsScripts() async throws {
    let accepted = UUID().uuidString.lowercased()
    let work = KCodeWork { bytes in
      #expect(try KCodeWork.needsFolder(bytes))
      let request = try HSRWire.decode(HSRHostRequest.self, from: bytes)
      #expect(request.plugin == "kcode" && request.appID == "kcode" && request.on == nil)
      let operation = try #require(HSRKCodeJobCommand.Operation(rawValue: request.operation))
      let job = try HSRKCodeJobCommand(operation: operation, payload: request.payload)
      #expect(job.directory == "." && job.arguments.contains("--work-folder"))
      let result: HSRCommandResult
      switch operation {
      case .startABSBuild:
        #expect(job.arguments.contains("Product") && job.arguments.contains("Indexer"))
        result = HSRCommandResult(exitCode: 0, output: accepted)
      case .startABSTest:
        #expect(job.arguments.contains("ParserTests") && job.arguments.contains("builder.mesh"))
        result = HSRCommandResult(exitCode: 0, output: accepted)
      case .startWorkflow:
        #expect(job.arguments.contains("compile"))
        result = HSRCommandResult(exitCode: 0, output: accepted)
      case .logs:
        #expect(job.arguments.contains(accepted))
        result = HSRCommandResult(exitCode: 0, output: "Building")
      case .cancel:
        #expect(job.arguments.contains(accepted))
        result = HSRCommandResult(exitCode: 1, output: "Job belongs to a different project")
      default: throw HSRToolError.missingArgument("an expected KCode action")
      }
      return try HSRWire.encode(HSRHostResponse(payload: job.response(to: result), error: nil))
    }
    var build = HSRKCode.ABSBuild()
    build.products = ["Product", "Indexer"]
    #expect(try await work.start(build) == accepted)
    var test = HSRKCode.ABSTest()
    test.filter = "ParserTests"
    test.outpost = "builder.mesh"
    #expect(try await work.start(test) == accepted)
    var workflow = HSRKCode.StartWorkflow()
    workflow.name = "compile"
    await #expect(throws: HSRToolError.self) { try await work.start(workflow) }
    workflow.confirmed = true
    #expect(try await work.start(workflow) == accepted)
    #expect(try await work.logs(accepted) == "Building")
    await #expect(throws: HSRPluginCallError.self) { try await work.cancel(accepted) }
  }

  @Test func mobileOutpostsKeepSchedulingOrderAndRequireExplicitApproval() async throws {
    let work = KCodeWork { bytes in
      let request = try HSRWire.decode(HSRHostRequest.self, from: bytes)
      let operation = try #require(HSRKCodeAdministration.Operation(rawValue: request.operation))
      let process = try HSRKCodeAdministration(operation: operation, payload: request.payload).process
      #expect(try KCodeWork.needsFolder(bytes) == (operation == .syncOutpost))
      if operation == .outpostStatus {
        return try HSRWire.encode(HSRHostResponse.success(HSRCommandResult(
          exitCode: 0, output: "zulu.mesh ready (clean only)\nalpha.mesh ready (edits allowed)\n")))
      }
      #expect(process.arguments == ["sync", "alpha.mesh"])
      return try HSRWire.encode(HSRHostResponse.success(HSRCommandResult(exitCode: 0, output: "Synced")))
    }
    let pool = try await work.outposts()
    #expect(pool.map(\.name) == ["zulu.mesh", "alpha.mesh"])
    #expect(pool.last?.status == "ready (edits allowed)")
    var sync = HSRKCode.SyncOutpost()
    sync.outpost = "alpha.mesh"
    await #expect(throws: HSRToolError.self) { try await work.sync(sync) }
    sync.confirmed = true
    #expect(try await work.sync(sync) == "Synced")
    await #expect(throws: HSRToolError.self) { try await work.trust(HSRKCode.TrustPeer()) }
    await #expect(throws: HSRToolError.self) { try await work.connect(HSRKCode.ConnectOutposts()) }
  }

  @Test func mobileDiscoveryKeepsPathsPrivateAndRefusalsVisible() async throws {
    let work = KCodeWork { bytes in
      let request = try HSRWire.decode(HSRHostRequest.self, from: bytes)
      #expect(try KCodeWork.needsFolder(bytes) == (request.operation == "workflows"))
      if request.operation == "workflows" {
        let output = try HSRWire.encode(["compile"]).base64EncodedString() + "\n"
        let names = try HSRKCodeAdministration.workflowNames(HSRCommandResult(exitCode: 0, output: output))
        return try HSRWire.encode(HSRHostResponse.success(names))
      }
      return try HSRWire.encode(HSRHostResponse(payload: nil, error: "Outpost denied this request"))
    }
    #expect(try await work.workflows() == ["compile"])
    #expect(throws: HSRToolError.self) {
      try HSRKCodeAdministration.workflowNames(HSRCommandResult(exitCode: 0, output: "compile\tTool\tPrivate Folder"))
    }
    await #expect(throws: HSRPluginCallError.self) { try await work.outposts() }
    await #expect(throws: HSRToolError.self) { try await work.restore(HSRKCode.RestoreRuntime()) }
  }
}

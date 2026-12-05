import HarmonyHSR
import Testing

@Suite("KCode outpost commands")
struct KCodeOutpostTests {
  @Test func workflowArgumentsCannotSelectAnotherProjectOrDaemonAction() throws {
    let input = ["alight-test", "--package", "subfolder", "--detach", "a b"]
    #expect(try HSRKCodeWorkflow.arguments(for: input) ==
      ["workflow", "alight-test", "--", "--package", "subfolder", "--detach", "a b"])
    for bad in [[], ["../script"], ["--list"], ["a/b"], ["name", "a\0b"], Array(repeating: "name", count: 257)] {
      #expect(throws: HSRToolError.self) { try HSRKCodeWorkflow.arguments(for: bad) }
    }
  }

  @Test func workflowSeparatesApprovedOutpostOptionsFromLiteralScriptArguments() throws {
    var request = HSRKCode.ABSWorkflow()
    request.name = "ios-release"
    request.arguments = ["--outpost", "wrong.mesh", "--detach", "--", "my-app"]
    let defaults = try HSRKCodeWorkflow.arguments(for: request)
    #expect(defaults == ["workflow", "ios-release", "--build-system", "abs", "--"] + request.arguments)
    request.outpost = "builder.mesh"
    request.includeGraphEdits = true
    let selected = try HSRKCodeWorkflow.arguments(for: request)
    #expect(selected == [
      "workflow", "ios-release", "--build-system", "abs", "--outpost", "builder.mesh",
      "--include-graph-edits", "--",
    ] + request.arguments)
    request.outpost = "builder.example"
    #expect(throws: HSRToolError.self) { try HSRKCodeWorkflow.arguments(for: request) }
  }

  @Test func buildsWithoutAliasesOrEditsByDefault() throws {
    let command = try build(HSRKCode.ABSBuild())
    #expect(command.executable == "kcode")
    #expect(command.directory == ".")
    #expect(command.arguments == ["build", "--build-system", "abs", "--no-kios", "--configuration", "Debug"])
  }

  @Test func checksMultipleProductsWithAnUploadedSDKAndGraphEdits() throws {
    let digest = String(repeating: "a1", count: 32)
    var request = HSRKCode.ABSBuild()
    request.package = "Tools/My Package"
    request.products = ["Editor Plus", "Indexer+"]
    request.configuration = .release
    request.outpost = "build-1.mesh"
    request.jobs = 3
    request.runtime = digest
    request.dryRun = true
    request.edits = .graph
    let command = try build(request)
    #expect(command.directory == request.package)
    #expect(command.arguments == [
      "build", "--build-system", "abs", "--no-kios", "--configuration", "Release", "--outpost", "build-1.mesh",
      "--products", "Editor Plus", "Indexer+", "--runtime", digest, "--dry-run", "--jobs", "3", "--include-graph-edits",
    ])
  }

  @Test func canSelectATargetOrSingleProductWithAnInstalledSDK() throws {
    var request = HSRKCode.ABSBuild()
    request.target = "Parser"
    request.swiftSDK = "wasm32-unknown-wasi"
    request.edits = .package
    let command = try build(request)
    #expect(command.arguments.suffix(5) == ["--target", "Parser", "--swift-sdk", "wasm32-unknown-wasi", "--include-edits"])
    request.products = ["Editor"]
    #expect(throws: HSRToolError.self) { try build(request) }
    request.target = nil
    let single = try build(request)
    #expect(single.arguments.contains("--product"))
    request.runtime = String(repeating: "0", count: 64)
    #expect(throws: HSRToolError.self) { try build(request) }
  }

  @Test func platformSelectionUsesTheSameSDKForBothSubmissionPaths() throws {
    for platform in [HSRKCode.RuntimePlatform.ios, .macos] {
      var request = HSRKCode.ABSBuild()
      request.platform = platform
      let plan = try build(request)
      let flags = ["--sdk", platform == .ios ? "ios" : "macosx"]
      #expect(plan.arguments.suffix(2).elementsEqual(flags))
      let job = try HSRKCodeJobCommand(operation: .startABSBuild, payload: HSRWire.encode(request))
      #expect(job.arguments.starts(with: plan.arguments))
      request.swiftSDK = "sdk-1"
      #expect(throws: HSRToolError.self) { try build(request) }
      request.swiftSDK = nil
      request.runtime = String(repeating: "1", count: 64)
      #expect(throws: HSRToolError.self) { try build(request) }
    }
  }

  @Test func testsOnTheNamedOutpostFromThePackageDirectory() throws {
    var request = HSRKCode.ABSTest()
    request.package = "Tools/Editor"
    request.filter = "ParserTests|EditorTests/open"
    #expect(throws: HSRToolError.self) { try test(request) }
    request.outpost = "build.mesh"
    request.edits = .graph
    request.jobs = 2
    let command = try test(request)
    #expect(command.executable == "abs")
    #expect(command.directory == request.package)
    #expect(command.arguments == [
      "test", "build.mesh", ".", "--filter", request.filter, "--jobs", "2", "--include-graph-edits",
    ])
    for filter in ["", ".*", "Suite|", "Suite//method", "Suite/", "1bad", "--include-edits"] {
      request.filter = filter
      #expect(throws: HSRToolError.self) { try test(request) }
    }
  }

  @Test(arguments: ["", "192.0.2.1", "build", "build..mesh", "build.mesh:44", "--include-graph-edits.mesh"])
  func rejectsUntrustedPeerNames(_ peer: String) throws {
    var request = HSRKCode.ABSBuild()
    request.outpost = peer
    #expect(throws: HSRToolError.self) { try build(request) }
  }

  @Test func refusesInvalidSelectionsBeforeStartingAProcess() throws {
    var request = HSRKCode.ABSBuild()
    for path in ["../private", "/other", "pkg/../../../other", "dir\\..\\private", "C:\\other"] {
      request.package = path
      #expect(throws: HSRToolError.self) { try build(request) }
    }
    request.package = "."
    for names in [["--include-graph-edits"], ["a", "a"], ["a", "--runtime"]] {
      request.products = names
      #expect(throws: HSRToolError.self) { try build(request) }
    }
    request.products = []
    request.jobs = 0
    #expect(throws: HSRToolError.self) { try build(request) }
    request.jobs = nil
    request.runtime = "latest"
    #expect(throws: HSRToolError.self) { try build(request) }
    request.runtime = nil
    request.swiftSDK = "--include-edits"
    #expect(throws: HSRToolError.self) { try build(request) }
  }

  @Test func encodesTheFullProductPoolInOneSubmission() throws {
    var request = HSRKCode.ABSBuild()
    request.products = (0..<64).map { "Tool\($0)" }
    let clock = ContinuousClock()
    let start = clock.now
    for _ in 0..<1_000 {
      let command = try build(request)
      #expect(command.arguments.suffix(request.products.count).elementsEqual(request.products))
    }
    print("KCode encoded 1,000 full ABS product pools in \(start.duration(to: clock.now)).")
  }

  private func build(_ request: HSRKCode.ABSBuild) throws -> HSRKCodeOutpost {
    try HSRKCodeOutpost(operation: "absBuild", payload: HSRWire.encode(request))
  }

  private func test(_ request: HSRKCode.ABSTest) throws -> HSRKCodeOutpost {
    try HSRKCodeOutpost(operation: "absTest", payload: HSRWire.encode(request))
  }
}

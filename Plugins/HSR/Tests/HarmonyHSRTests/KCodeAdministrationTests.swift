import Foundation
import HarmonyHSR
import Testing

extension KCodeOutpostTests {
  private func management(
    _ operation: HSRKCodeAdministration.Operation, _ value: some Encodable
  ) throws -> HSRProcessRequest {
    let command = try HSRKCodeAdministration(operation: operation, payload: HSRWire.encode(value))
    let process = command.process
    let usesKCode = operation == .workflows || operation == .createWorkflow || operation == .prepareDeviceData
    #expect(process.executable == (usesKCode ? "kcode" : "abs"))
    #expect(process.readOnly == false && process.showsOutput == false)
    #expect(process.environment == nil && process.input == nil && process.inputAsFile == nil)
    return process
  }

  @Test func preparingDeviceDataRequiresConfirmationAndAPinnedOutpost() throws {
    var request = HSRKCode.PrepareDeviceData()
    request.digest = String(repeating: "d", count: 64)
    request.outpost = "builder.mesh"
    #expect(throws: HSRToolError.self) { try management(.prepareDeviceData, request) }
    request.confirmed = true
    let base = ["sdk", "device-data", "--outpost", "builder.mesh", "--runtime", request.digest, "--quiet", "--jobs", "2"]
    #expect(try management(.prepareDeviceData, request).arguments == base)
    request.includeGraphEdits = true
    #expect(try management(.prepareDeviceData, request).arguments == base + ["--include-graph-edits"])
    request.jobs = 9
    #expect(throws: HSRToolError.self) { try management(.prepareDeviceData, request) }
    request.jobs = 1
    request.digest = "latest"
    #expect(throws: HSRToolError.self) { try management(.prepareDeviceData, request) }
  }

  @Test func peerSetupRequiresApprovalAndVerifiedInputs() throws {
    #expect(try management(.absIdentity, "").arguments == ["identity"])
    #expect(try management(.outpostStatus, "").arguments == ["status"])
    #expect(try management(.workflows, "").arguments == ["workflow", "--list", "--kten"])
    #expect(throws: HSRToolError.self) { try management(.outpostStatus, "--help") }
    #expect(throws: HSRToolError.self) { try management(.registerOutpost, false) }
    let register = try management(.registerOutpost, true)
    #expect(register.arguments == ["register", "."] && register.directory == ".")
    var trust = HSRKCode.TrustPeer()
    trust.peer = "submitter.mesh"
    trust.publicKey = Data(repeating: 42, count: 32).base64EncodedString()
    #expect(throws: HSRToolError.self) { try management(.trustPeer, trust) }
    trust.confirmed = true
    #expect(try management(.trustPeer, trust).arguments == ["trust", trust.peer, trust.publicKey])
    trust.publicKey = Data(repeating: 42, count: 64).base64EncodedString()
    #expect(throws: HSRToolError.self) { try management(.trustPeer, trust) }

    var service = HSRKCode.InstallOutpost()
    service.client = trust.peer
    #expect(throws: HSRToolError.self) { try management(.installOutpost, service) }
    service.confirmed = true
    #expect(try management(.installOutpost, service).arguments == ["install-service", service.client])
    service.allowEdits = true
    #expect(try management(.installOutpost, service).arguments == ["install-service", service.client, "--allow-edits"])
    service.client = "192.0.2.1"
    #expect(throws: HSRToolError.self) { try management(.installOutpost, service) }
  }

  @Test func poolReplacementIsOneApprovedCallForDistinctMeshNames() throws {
    var pool = HSRKCode.ConnectOutposts()
    pool.outposts = ["one.mesh", "two.mesh"]
    #expect(throws: HSRToolError.self) { try management(.connectOutposts, pool) }
    pool.confirmed = true
    #expect(try management(.connectOutposts, pool).arguments == ["connect"] + pool.outposts)
    for hosts in [[], ["one.mesh", "one.mesh"], ["one.mesh", "--another"], ["worker.example"]] {
      pool.outposts = hosts
      #expect(throws: HSRToolError.self) { try management(.connectOutposts, pool) }
    }
    var sync = HSRKCode.SyncOutpost()
    sync.outpost = "one.mesh"
    #expect(throws: HSRToolError.self) { try management(.syncOutpost, sync) }
    sync.confirmed = true
    #expect(try management(.syncOutpost, sync).arguments == ["sync", sync.outpost])
  }

  @Test func catalogQueriesStayPrivateAndBounded() throws {
    #expect(try management(.runtimes, "worker.mesh").arguments == ["runtime", "list", "worker.mesh"])
    #expect(throws: HSRToolError.self) { try management(.runtimes, "worker") }
    #expect(try management(.cloudRuntimes, "").arguments == ["runtime", "cloud"])
    let digest = String(repeating: "1a", count: 32)
    #expect(try management(.cloudRuntime, digest).arguments == ["runtime", "show", digest])
    #expect(throws: HSRToolError.self) { try management(.cloudRuntime, "latest") }
    let next = Data("catalog".utf8).base64EncodedString()
    #expect(try management(.cloudRuntimes, next).arguments == ["runtime", "cloud", "--before", next])
    for cursor in ["--before", "a\nb", String(repeating: "A", count: 4096)] {
      #expect(throws: HSRToolError.self) { try management(.cloudRuntimes, cursor) }
    }
    for platform in [HSRKCode.RuntimePlatform.ios, .macos] {
      #expect(try management(.latestRuntime, platform).arguments == ["runtime", "latest", platform.rawValue])
    }
    #expect(throws: (any Error).self) { try management(.latestRuntime, "--help") }
    #expect(HSRKCodeAdministration.Operation(rawValue: "serve") == nil)
  }

  @Test func uploadUsesHostCheckedWorkFolderAndRestorePinsExactDigest() throws {
    var upload = HSRKCode.UploadRuntime()
    upload.bundle = "SDKs/My SDK.artifactbundle"
    upload.sdkID = "sdk-1.0+build"
    upload.outpost = "one.mesh"
    #expect(throws: HSRToolError.self) { try management(.uploadRuntime, upload) }
    upload.confirmed = true
    let command = try management(.uploadRuntime, upload)
    #expect(command.arguments == ["runtime", "upload", upload.outpost, upload.sdkID, "."])
    #expect(command.directory == upload.bundle)
    upload.sdkID = "--allow-edits"
    #expect(throws: HSRToolError.self) { try management(.uploadRuntime, upload) }
    upload.sdkID = "sdk"
    for path in ["../other.artifactbundle", "/other.artifactbundle", "dir\\other.artifactbundle", "bundle.zip"] {
      upload.bundle = path
      #expect(throws: HSRToolError.self) { try management(.uploadRuntime, upload) }
    }
    var restore = HSRKCode.RestoreRuntime()
    restore.digest = String(repeating: "1a", count: 32)
    restore.outpost = "two.mesh"
    #expect(throws: HSRToolError.self) { try management(.restoreRuntime, restore) }
    restore.confirmed = true
    #expect(try management(.restoreRuntime, restore).arguments == ["runtime", "restore", restore.outpost, restore.digest])
    for digest in ["latest", "a", restore.digest.uppercased(), "--help"] {
      restore.digest = digest
      #expect(throws: HSRToolError.self) { try management(.restoreRuntime, restore) }
    }
  }

  @Test func importingAnSDKConfinesTheSourceAndNeedsNoOutpost() throws {
    var request = HSRKCode.ImportRuntime()
    request.source = "My SDKs/iOS SDK.absruntime"
    #expect(throws: HSRToolError.self) { try management(.importRuntime, request) }
    request.confirmed = true
    let archive = try management(.importRuntime, request)
    #expect(archive.directory == "My SDKs")
    #expect(archive.arguments == ["runtime", "import", "iOS SDK.absruntime"])
    request.sdkID = "unrelated"
    #expect(throws: HSRToolError.self) { try management(.importRuntime, request) }
    request.sdkID = nil
    for path in ["../bad.absruntime", "foo/../bad.absruntime", "/other.absruntime", "s/--opt.absruntime",
                 "foo/../\u{301}bad.absruntime", "archive.zip"] {
      request.source = path
      #expect(throws: HSRToolError.self) { try management(.importRuntime, request) }
    }
    request.source = "Bundles/Swift.artifactbundle"
    let auto = try management(.importRuntime, request)
    #expect(auto.directory == request.source)
    #expect(auto.arguments == ["runtime", "import", "."])
    request.sdkID = "ios-1"
    #expect(try management(.importRuntime, request).arguments == ["runtime", "import", ".", "--sdk-id", "ios-1"])
    request.sdkID = "--override"
    #expect(throws: HSRToolError.self) { try management(.importRuntime, request) }
  }

  @Test func createWorkflowUsesOnlyTheApprovedNameInWork() throws {
    var request = HSRKCode.CreateWorkflow()
    request.name = "export-assets"
    #expect(throws: HSRToolError.self) { try management(.createWorkflow, request) }
    request.confirmed = true
    let command = try management(.createWorkflow, request)
    #expect(command.directory == ".")
    #expect(command.arguments == ["workflow", "--create", request.name])
    for name in ["", "../package", "--detach", "print(1)", "a --package /other"] {
      request.name = name
      #expect(throws: HSRToolError.self) { try management(.createWorkflow, request) }
    }
  }

  @Test func backgroundWorkflowAcceptsOnlyAnApprovedProjectName() throws {
    func launch(_ request: HSRKCode.StartWorkflow) throws -> HSRKCodeJobCommand {
      try HSRKCodeJobCommand(operation: .startWorkflow, payload: HSRWire.encode(request))
    }
    var run = HSRKCode.StartWorkflow()
    run.name = "deploy-assets"
    #expect(throws: HSRToolError.self) { try launch(run) }
    run.confirmed = true
    let job = try launch(run)
    #expect(job.directory == ".")
    #expect(job.arguments == ["workflow", run.name, "--build-system", "abs", "--work-folder", ".", "--detach"])
    for name in ["x -- --input", "../x", "--create", ""] {
      run.name = name
      #expect(throws: HSRToolError.self) { try launch(run) }
    }
  }

  @Test func encodesFullApprovedOutpostPools() throws {
    var pool = HSRKCode.ConnectOutposts()
    pool.confirmed = true
    pool.outposts = (1...31).map { "builder-\($0).mesh" }
    let start = ContinuousClock.now
    for _ in 0..<1_000 {
      let command = try HSRKCodeAdministration(operation: .connectOutposts, payload: HSRWire.encode(pool))
      #expect(command.process.arguments.dropFirst().elementsEqual(pool.outposts))
    }
    print("Encoded 1,000 full outpost pools in \(start.duration(to: .now)).")
  }
}

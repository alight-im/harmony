import Foundation
import HSRAppPackage
import HSRScriptInterfaceExtraction
import Testing

@Suite("First-party App requests")
struct FirstPartyRequestTests {
  @Test("KCode can select an executable by target when running a package")
  func runTarget() throws {
    let file = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent().appending(path: "Sources/HarmonyHSR/HSRKCode/HSRKCode.swift")
    let source = try String(contentsOf: file, encoding: .utf8)
    let interface = try ScriptInterfaceExtractor(app: "kcode", module: "HSRKCode")
      .extract(sources: [(file.path, source)]).interface
    let run = try #require(interface.types.first { $0.name == "HSRKCode.Run" })
    guard case .request(let fields) = run.kind else {
      Issue.record("KCode's run options are missing from the script interface")
      return
    }
    #expect(fields.contains { $0.name == "target" && $0.type == "String?" })
    let daemon = interface.functions.filter { $0.operation.hasPrefix("start") }
    #expect(Set(daemon.map(\.operation)) == ["startBuild", "startTest", "startABSBuild", "startABSTest", "startWorkflow"])
    #expect(daemon.allSatisfy { $0.returns == "String" })
    #expect(interface.functions.contains { $0.operation == "status" && $0.returns == "Job" })
    #expect(interface.functions.contains { $0.operation == "jobs" && $0.returns == "[Job]" })
    #expect(interface.functions.contains { $0.operation == "logs" })
    #expect(interface.functions.contains { $0.operation == "cancel" })
    #expect(interface.functions.contains { $0.operation == "workflow" && $0.request == "[name] + arguments" })
    for name in ["absIdentity", "trustPeer", "registerOutpost", "installOutpost", "connectOutposts",
                 "outpostStatus", "syncOutpost", "runtimes", "cloudRuntimes", "cloudRuntime", "latestRuntime", "uploadRuntime",
                 "importRuntime", "restoreRuntime", "downloadRuntime", "absWorkflow", "createWorkflow"] {
      #expect(interface.functions.contains { $0.operation == name && $0.returns == "HSRCommandResult" }, "\(name)")
    }
    #expect(interface.functions.contains { $0.operation == "workflows" && $0.returns == "[String]" })
    for (operation, name) in [("absBuild", "ABSBuild"), ("absTest", "ABSTest")] {
      #expect(interface.functions.contains { $0.operation == operation })
      let request = try #require(interface.types.first { $0.name == "HSRKCode." + name })
      guard case .request(let options) = request.kind else {
        Issue.record("KCode is missing the request for \(operation)")
        continue
      }
      #expect(options.contains { $0.name == "edits" })
      #expect(options.contains { $0.name == "outpost" })
    }
  }

  @Test("first-party Apps extract their order-free requests")
  func firstPartyApps() throws {
    let sdk = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent().appending(path: "Sources/HarmonyHSR", directoryHint: .isDirectory)
    let apps = [
      ("HSRACS", "acs"), ("HSRAWS", "aws"), ("HSRCargo", "cargo-tools"),
      ("HSRHarmonyServer", "harmony-server"), ("HSRMeshScale", "meshscale"), ("HSRSwift", "swift-tools"),
      ("HSRAlightBuild", "alight-build"), ("HSRMail", "mail"),
    ]
    for (module, app) in apps {
      let directory = sdk.appending(path: module, directoryHint: .isDirectory)
      let files = try FileManager.default.contentsOfDirectory(atPath: directory.path(percentEncoded: false))
        .filter { $0.hasSuffix(".swift") }.sorted().map { directory.appending(component: $0) }
      try #require(!files.isEmpty, "Missing Swift sources for \(module) at \(directory.path)")
      let sources = try files.map { (path: $0.path(percentEncoded: false), text: try String(contentsOf: $0, encoding: .utf8)) }
      let interface = try ScriptInterfaceExtractor(app: app, module: module).extract(sources: sources).interface
      if module == "HSRACS" {
        let creation = try #require(interface.functions.first { $0.name == "createCairnRepository" })
        #expect(creation.operation == "repositories.create")
        #expect(creation.returns == "HSRACSCairnCreation")
        #expect(creation.machine == "machine")
        let deletion = try #require(interface.functions.first { $0.name == "deleteCairnRepository" })
        #expect(deletion.operation == "repositories.delete")
        #expect(deletion.returns == "HSRACSDeleted")
        #expect(deletion.machine == "machine")
        let compose = try #require(interface.functions.first { $0.name == "composeBootRelease" })
        #expect(compose.operation == "fleet.releases.compose")
        #expect(compose.returns == "String")
        #expect(compose.machine == "machine")
        #expect(interface.types.contains { $0.name == "HSRACSBootSources" })
      }
      #expect(!interface.functions.isEmpty, "\(module) has no extracted functions")
      #expect(interface.types.contains { if case .request = $0.kind { true } else { false } }, "\(module) has no request")
    }
  }
}

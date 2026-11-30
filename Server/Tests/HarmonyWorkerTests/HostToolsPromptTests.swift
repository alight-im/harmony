import Foundation
import HarmonyCore
import Testing

@testable import HarmonyWorker

/// The Work prompt names the host tools a computer reported missing
/// (PLUGIN_ARCHITECTURE.md, Required host tools).
@Suite("Host tools in the Work prompt")
struct HostToolsPromptTests {
  let meshScale = AppDetails(
    name: "MeshScale", summary: "Mesh", description: "", publisher: "", icon: nil,
    hasUI: false, hasPlugin: true, hasHelper: false, functions: [], module: "HSRMeshScale",
    hostTools: ["meshscale"])

  func device(_ name: String, missing: [String]?, found: [String]? = nil) -> TunnelDeviceRecord {
    TunnelDeviceRecord(
      owner: "o", device: name, name: name, platform: .macOS, keyHash: "", seen: 1_000, created: 0,
      hostTools: found, missingTools: missing)
  }

  @Test func machineLineListsMissingToolsWithTheirApps() {
    let lines = ReplyRun.machineLines(
      devices: [device("iMac", missing: ["meshscale"]), device("Server", missing: [], found: ["meshscale"])],
      folders: [], folder: nil, at: 2_000, apps: [meshScale])
    #expect(lines[0].hasSuffix("; missing host tools: `meshscale` (MeshScale)"))
    #expect(!lines[1].contains("missing host tools"))
  }

  @Test func missingToolsNameEveryComputerLackingThem() {
    // A computer whose agent does not report yet counts as neither.
    let missing = ReplyRun.missingTools(on: [device("iMac", missing: ["meshscale"]), device("Old", missing: nil)])
    #expect(missing == ["meshscale": ["iMac (`\(TunnelDeviceRecord.machine(of: "iMac"))`)"]])
  }
}

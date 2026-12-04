import Foundation
import HSRAppPackage
import HSRScriptInterfaceExtraction
import Testing

@Suite("First-party App requests")
struct FirstPartyRequestTests {
  @Test("first-party Apps extract their order-free requests")
  func firstPartyApps() throws {
    let sdk = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent().appending(path: "Sources/HarmonyHSR", directoryHint: .isDirectory)
    let apps = [
      ("HSRACS", "acs"), ("HSRAWS", "aws"), ("HSRCargo", "cargo-tools"),
      ("HSRHarmonyServer", "harmony-server"), ("HSRMeshScale", "meshscale"), ("HSRSwift", "swift-tools"),
      ("HSRAlightBuild", "alight-build"),
    ]
    for (module, app) in apps {
      let directory = sdk.appending(path: module, directoryHint: .isDirectory)
      let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        .filter { $0.pathExtension == "swift" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
      let sources = try files.map { (path: $0.path(percentEncoded: false), text: try String(contentsOf: $0, encoding: .utf8)) }
      let interface = try ScriptInterfaceExtractor(app: app, module: module).extract(sources: sources).interface
      #expect(!interface.functions.isEmpty, "\(module) has no extracted functions")
      #expect(interface.types.contains { if case .request = $0.kind { true } else { false } }, "\(module) has no request")
    }
  }
}

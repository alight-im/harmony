import Foundation
import HSRAppPackage
import Testing

@testable import HarmonyHSR

/// Required host tools (PLUGIN_ARCHITECTURE.md): what a computer reports
/// and what a package may declare.
@Suite("Host tools")
struct HSRHostToolsTests {
  func app(_ id: String, tools: [String]) -> HSRInstalledApps.Interface {
    HSRInstalledApps.Interface(
      app: id, name: id, summary: "", interface: HSRScriptInterface(module: "HSR\(id)", functions: []), hostTools: tools)
  }

  @Test func reportSplitsFoundAndMissingOnce() {
    // `sh` is on every login PATH; the other name is on none.
    let absent = "hsr-host-tool-that-does-not-exist"
    let report = HSRHostTools.report(of: [app("a", tools: ["sh", absent]), app("b", tools: [absent])])
    #expect(report.found == ["sh"])
    #expect(report.missing == [absent])
  }

  @Test func statusesFilterByApp() {
    let statuses = HSRHostTools.statuses(of: [app("a", tools: ["sh"]), app("b", tools: ["x"])], app: "a")
    #expect(statuses.map(\.tool) == ["sh"])
    #expect(statuses[0].isAvailable)
  }

  @Test func packageRefusesUnusableHostToolNames() {
    for name in ["bin/tool", "bad\tname", "bad;name", "", ".", ".."] {
      let package = HSRAppPackage(
        id: "bad", name: "Bad", version: "1", summary: "", description: "", hostTools: [name])
      #expect { try package.validate() } throws: { error in
        (error as? HSRAppPackageError) == .invalidHostTool("bad", name)
      }
      #expect(HSRHostTools.locate(name) == nil)
    }
  }

  @Test func configuredAndInstalledCairnUseHostProcessResolution() throws {
    let root = URL.temporaryDirectory.appending(path: "hsr-host-tools-\(UUID().uuidString)", directoryHint: .isDirectory)
    let installed = root.appending(path: "Applications/Cairn.app/Contents/Helpers/cairn")
    try FileManager.default.createDirectory(at: installed.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("#!/bin/sh\n".utf8).write(to: installed)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: installed.path(percentEncoded: false))
    #expect(HSRHostTools.locate("cairn", in: [], environment: [:], home: root) == installed)
    let configured = root.appending(path: "configured")
    try Data("#!/bin/sh\n".utf8).write(to: configured)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: configured.path(percentEncoded: false))
    #expect(HSRHostTools.locate(
      "cairn", in: [], environment: ["HARMONY_CAIRN_EXECUTABLE": configured.path(percentEncoded: false)], home: root)
      == configured)
    #expect(HSRHostTools.locate("Applications", in: [root.path(percentEncoded: false)], environment: [:], home: root) == nil)
    try FileManager.default.removeItem(at: root)
  }
}

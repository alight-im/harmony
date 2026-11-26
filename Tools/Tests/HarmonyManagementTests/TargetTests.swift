import Foundation
import HarmonyManagement
import Testing

@Suite("Targets")
struct TargetTests {
  private func workspace(in directory: URL) -> HarmonyWorkspace { HarmonyWorkspace(root: directory) }

  private func target(_ target: BuildTarget, unavailable: Bool) -> StubTarget {
    StubTarget(target: target, unavailable: unavailable)
  }

  @Test func macFailsClearlyWithoutAppPackage() async throws {
    try await withTemporaryDirectory { directory in
      let mac = MacTarget(workspace: workspace(in: directory), environment: [:], console: .silent)
      #expect(throws: ToolError.self) { try mac.checkAvailable() }
    }
  }

  @Test func iosFailsWithoutAppPackageManifestOrXtool() async throws {
    try await withTemporaryDirectory { directory in
      let workspace = workspace(in: directory)
      let ios = IOSTarget(workspace: workspace, environment: [:], console: .silent, path: "")
      #expect(throws: ToolError.self) { try ios.checkAvailable() }

      try FileManager.default.createDirectory(at: workspace.app, withIntermediateDirectories: true)
      try "// package".write(to: workspace.appManifest, atomically: true, encoding: .utf8)
      #expect(throws: ToolError.self) { try ios.checkAvailable() }

      try "version: 1\n".write(to: workspace.xtoolManifest, atomically: true, encoding: .utf8)
      #expect(throws: ToolError.programMissing(name: "xtool", hint: IOSTarget.installHint)) {
        try ios.checkAvailable()
      }
      let message = ToolError.programMissing(name: "xtool", hint: IOSTarget.installHint).errorDescription
      #expect(message?.contains("xtool.sh") == true)
    }
  }

  @Test func namedUnavailableTargetFails() throws {
    let deployer = Deployer(
      targets: [target(.server, unavailable: false), target(.ios, unavailable: true)], console: .silent)
    #expect(throws: ToolError.self) { try deployer.select([.ios]) }
    let actual = try deployer.select([.server]).map(\.target)
    #expect(actual == [.server])
  }

  @Test func implicitSelectionSkipsUnavailableTargets() throws {
    let deployer = Deployer(
      targets: [target(.server, unavailable: false), target(.mac, unavailable: true), target(.ios, unavailable: true)],
      console: .silent)
    let actual = try deployer.select([]).map(\.target)
    #expect(actual == [.server])
  }

  @Test func deployBuildsEverythingBeforeInstalling() async throws {
    let log = CallLog()
    let deployer = Deployer(
      targets: [StubTarget(target: .server, log: log), StubTarget(target: .mac, log: log)], console: .silent)
    try await deployer.deploy([])
    #expect(await log.calls == ["build server", "build mac", "install server", "install mac"])
  }

  @Test func workspaceHonoursEnvironmentOverride() {
    let workspace = HarmonyWorkspace.locate(environment: ["HARMONY_ROOT": "/tmp/h"])
    #expect(workspace.server.path == "/tmp/h/Server")
    #expect(workspace.serverExecutable(.release).path == "/tmp/h/Server/.build/release/harmonyd")
    #expect(workspace.serverExecutable(.debug).path == "/tmp/h/Server/.build/debug/harmonyd")
    let located = HarmonyWorkspace.locate(environment: [:], sourceFile: "/x/harmony-swift/Tools/Sources/HarmonyManagement/F.swift")
    #expect(located.root.path == "/x/harmony-swift")
  }

  @Test func executableLocatorSearchesPath() async throws {
    try await withTemporaryDirectory { directory in
      let tool = directory.appending(path: "mytool")
      try "#!/bin/sh\n".write(to: tool, atomically: true, encoding: .utf8)
      try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tool.path)
      #expect(ExecutableLocator.find("mytool", path: directory.path)?.lastPathComponent == "mytool")
      #expect(ExecutableLocator.find("nothere", path: directory.path) == nil)
    }
  }
}

actor CallLog {
  private(set) var calls: [String] = []
  func add(_ call: String) { calls.append(call) }
}

struct StubTarget: DeploymentTarget {
  let target: BuildTarget
  var unavailable = false
  var log = CallLog()

  func checkAvailable() throws {
    if unavailable { throw ToolError.targetUnavailable(target: target.rawValue, reason: "stub") }
  }
  func build() async throws { await log.add("build \(target.rawValue)") }
  func install() async throws { await log.add("install \(target.rawValue)") }
}

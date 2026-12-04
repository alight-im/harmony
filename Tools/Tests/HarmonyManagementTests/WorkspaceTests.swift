import Foundation
import HarmonyManagement
import Testing

@Suite("Workspace")
struct WorkspaceTests {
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

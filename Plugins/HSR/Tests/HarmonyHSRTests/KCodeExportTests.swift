#if os(macOS) || os(Linux)
import Foundation
@testable import HarmonyHSR
import Testing

extension KCodeOutpostTests {
  @Test func privateSDKExportChecksTheActualWorkFolderAndPinsTheFilename() throws {
    let files = FileManager.default
    let base = files.temporaryDirectory.appending(component: UUID().uuidString)
    let folder = base.appending(component: "Archives")
    try files.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    defer {
      do { try files.removeItem(at: base) }
      catch { Issue.record("Could not remove the test archive directory. \(error)") }
    }
    let router = HSRCapabilityRouter(workFolder: folder, timeoutSeconds: 1)
    var export = HSRKCode.DownloadRuntime()
    export.digest = String(repeating: "1a", count: 32)
    #expect(throws: HSRToolError.self) { try router.runtimeExport(export) }
    export.confirmed = true
    let command = try router.runtimeExport(export)
    #expect(command.executable == "abs" && command.directory == ".")
    #expect(command.arguments == ["runtime", "download", export.digest, export.digest + ".absruntime"])
    #expect(command.readOnly == false && command.showsOutput == false)
    let digest = export.digest
    export.digest = "../" + digest
    #expect(throws: HSRToolError.self) { try router.runtimeExport(export) }
    export.digest = digest

    try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path)
    #expect(throws: HSRToolError.self) { try router.runtimeExport(export) }
    try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
    for marker in [".git", ".cairnignore", "Package.swift"] {
      let file = base.appending(component: marker)
      try Data().write(to: file)
      #expect(throws: HSRToolError.self) { try router.runtimeExport(export) }
      try files.removeItem(at: file)
    }
    let shared = base.appending(component: "Public")
    try files.moveItem(at: folder, to: shared)
    let sharedRouter = HSRCapabilityRouter(workFolder: shared, timeoutSeconds: 1)
    #expect(throws: HSRToolError.self) { try sharedRouter.runtimeExport(export) }
  }

  @Test func aClaimedPluginIdentityCannotAuthorizeSDKExport() throws {
    var export = HSRKCode.DownloadRuntime()
    export.confirmed = true
    export.digest = String(repeating: "ab", count: 32)
    let request = try HSRRemoteCall.request(plugin: "HSR", operation: "kcode.downloadRuntime",
                                            payload: HSRWire.encode(export), appID: "kcode")
    let modules = HSRPluginModuleSession(known: [:])
    let owner = HSRCapabilityRouter(workFolder: .temporaryDirectory, timeoutSeconds: 1)
    let bot = HSRCapabilityRouter(workFolder: .temporaryDirectory, timeoutSeconds: 1, runsPrograms: false)
    for result in [
      owner.respond(to: request),
      owner.respond(to: request, fromApp: "other", plugins: modules),
      bot.respond(to: request, fromApp: "kcode", plugins: modules),
    ] {
      #expect(throws: HSRPluginCallError.self) { try HSRRemoteCall.payload(of: result) }
    }
  }
}
#endif

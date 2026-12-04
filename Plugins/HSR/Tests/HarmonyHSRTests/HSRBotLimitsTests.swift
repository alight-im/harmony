import Foundation
import HarmonyLocations
import Testing

@testable import HarmonyHSR

@Suite("What a Bot's script cannot reach")
struct HSRBotLimitsTests {
  @Test("a Bot gets no program run that its App did not mark read only, and the reason is one plain sentence")
  func programs() throws {
    let router = HSRCapabilityRouter(
      workFolder: FileManager.default.temporaryDirectory, timeoutSeconds: 5, runsPrograms: false)
    let request = try HSRRemoteCall.request(
      plugin: "HSR", operation: "process.run",
      payload: HSRWire.encode(HSRProcessRequest(executable: "true", arguments: [])), appID: nil)
    let answer = router.respond(to: request, fromApp: "demo", plugins: HSRPluginModuleSession(known: [:]))
    let error = #expect(throws: (any Error).self) { try HSRRemoteCall.payload(of: answer) }
    #expect(error?.localizedDescription.contains("A Bot can only use tools marked read only, and this one isn't.") == true)
  }

  @Test("a Bot gets a run its App marks read only; a script's own mark counts for nothing")
  func markedPrograms() throws {
    let router = HSRCapabilityRouter(
      workFolder: FileManager.default.temporaryDirectory, timeoutSeconds: 5, runsPrograms: false)
    let request = try HSRRemoteCall.request(
      plugin: "HSR", operation: "process.run",
      payload: HSRWire.encode(HSRProcessRequest(executable: "echo", arguments: ["read"], readOnly: true)), appID: nil)
    let modules = HSRPluginModuleSession(known: [:])
    let answer = router.respond(to: request, fromApp: "demo", plugins: modules)
    let result = try HSRWire.decode(HSRCommandResult.self, from: HSRRemoteCall.payload(of: answer))
    #expect(result.output.contains("read"))
    #expect(throws: (any Error).self) {
      try HSRRemoteCall.payload(of: router.respond(to: request, fromApp: nil, plugins: modules))
    }
  }

  private static let home = HarmonyLocations.home

  private static func refused(_ path: String) -> Bool {
    HSRPrivateFolders.contained(in: URL(filePath: path, directoryHint: .isDirectory)) != nil
  }

  @Test("a private folder, one holding it and one inside it are refused", arguments: [
    "", ".alight", ".alight/accounts", ".cairn", ".config/harmony", ".harmony", ".harmony/logs", ".harmony/mounts",
    ".harmony/mounts/.state", ".harmony/plugins/x", ".local/share/harmony-cli",
  ])
  func privateFolders(relative: String) {
    #expect(Self.refused(Self.home.appending(path: relative).path(percentEncoded: false)))
  }

  @Test("the data folder is refused as the tunnel writes it")
  func data() {
    #expect(Self.refused(HarmonyLocations.data.path(percentEncoded: false)))
    #expect(Self.refused(HarmonyLocations.data.appending(path: "replicas").path(percentEncoded: false)))
    #expect(Self.refused(HarmonyLocations.dataDirectory.path(percentEncoded: false)))
    #expect(Self.refused("/"))
  }

  @Test("the Bot's folder, a mount and an ordinary folder are worked in", arguments: [
    ".harmony/bot", ".harmony/bot/notes", ".harmony/mounts/app-chat", ".harmony/mounts/app-chat/src", "Work",
    ".config/other",
  ])
  func workable(relative: String) {
    #expect(!Self.refused(Self.home.appending(path: relative).path(percentEncoded: false)))
  }

  @Test("a private folder which is a link is refused by its name and by where it leads")
  func linked() throws {
    let files = FileManager.default
    let scratch = files.temporaryDirectory.appending(path: "harmony-private-\(UUID().uuidString)")
      .resolvingSymlinksInPath()
    let home = scratch.appending(path: "home")
    let elsewhere = scratch.appending(path: "elsewhere/alight")
    for folder in [home, elsewhere] { try files.createDirectory(at: folder, withIntermediateDirectories: true) }
    try files.createSymbolicLink(at: home.appending(path: ".alight"), withDestinationURL: elsewhere)
    try files.createSymbolicLink(at: scratch.appending(path: "way"), withDestinationURL: elsewhere)
    func refused(_ work: URL) -> Bool {
      HSRPrivateFolders.contained(in: work, homes: [home], environment: [:]) != nil
    }
    for work in [home, home.appending(path: ".alight"), elsewhere, scratch.appending(path: "way"), scratch] {
      #expect(refused(work), "\(work.path)")
    }
    #expect(!refused(home.appending(path: "Work")))
    try files.removeItem(at: scratch)
  }

  @Test("CAIRN_HOME keeps its sign-in private without refusing every folder in it")
  func cairnHome() {
    let home = URL(filePath: "/nobody/home")
    func refused(_ work: String, cairn: String) -> Bool {
      HSRPrivateFolders.contained(in: URL(filePath: work), homes: [home], environment: ["CAIRN_HOME": cairn]) != nil
    }
    #expect(!refused("/nobody/home/Work", cairn: "/nobody/home"))
    #expect(refused("/nobody/home", cairn: "/nobody/home"))
    #expect(refused("/srv/cairn", cairn: "/srv/cairn"))
    #expect(refused("/srv", cairn: "/srv/cairn"))
    #expect(!refused("/srv/work", cairn: "/srv/cairn"))
  }
}

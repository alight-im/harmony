#if os(macOS) || os(Linux)
import Foundation
@testable import HarmonyHSR
import Testing

struct BoardAccessTests {
  @Test(arguments: ["workspaces", "channels", "createChannel", "messages", "send", "replies", "reply"])
  func theBoardPluginAloneCanReachItsHostOperations(name: String) throws {
    let router = HSRCapabilityRouter(
      workFolder: FileManager.default.temporaryDirectory, timeoutSeconds: 1,
      botData: { _ in throw HSRCapabilityError.appDataUnavailable },
      appData: { app, operation, bytes in
        let request = try HSRWire.decode(HSRBoardRequest.self, from: bytes)
        #expect(app == "aven-boards")
        #expect(operation == "boards." + name)
        #expect(request.workspace == "o-team")
        return try HSRWire.encode(HSRCommandResult(exitCode: 0, output: operation))
      },
      relay: { _, _ in
        Issue.record("A board operation reached a relay")
        return Data()
      })
    let request = try HSRRemoteCall.request(
      plugin: "HSR", operation: "boards." + name,
      payload: HSRWire.encode(HSRBoardRequest(workspace: "o-team")), appID: "aven-boards")
    let modules = HSRPluginModuleSession(known: [:])
    for app in [nil, "aven", "acs", "other"] as [String?] {
      let denied = router.respond(to: request, fromApp: app, plugins: modules)
      #expect(throws: HSRPluginCallError.self) { try HSRRemoteCall.payload(of: denied) }
    }
    let accepted = router.respond(to: request, fromApp: "aven-boards", plugins: modules)
    let result = try HSRWire.decode(HSRCommandResult.self, from: HSRRemoteCall.payload(of: accepted))
    #expect(result.succeeded && result.output == "boards." + name)
    let relayed = try HSRRemoteCall.request(
      plugin: "aven-boards", operation: name, payload: HSRWire.encode(HSRBoardRequest()), appID: nil, on: "other")
    #expect(throws: HSRPluginCallError.self) { try HSRRemoteCall.payload(of: router.respond(to: relayed)) }
    let process = try HSRRemoteCall.request(
      plugin: "HSR", operation: "process.run", payload: Data(), appID: "aven-boards")
    let refused = router.respond(to: process, fromApp: "aven-boards", plugins: modules)
    #expect(throws: HSRPluginCallError.self) { try HSRRemoteCall.payload(of: refused) }
  }
}
#endif

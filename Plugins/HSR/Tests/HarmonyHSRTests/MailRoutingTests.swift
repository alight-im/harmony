import Foundation
import Testing

@testable import HarmonyHSR

@Suite("Mail capabilities")
struct MailRoutingTests {
  @Test("The host verifies which plugin is running, regardless of an app ID supplied by the script")
  func origin() throws {
    let router = HSRCapabilityRouter(
      workFolder: FileManager.default.temporaryDirectory, timeoutSeconds: 5,
      appData: { app, operation, payload in
        #expect(app == "mail")
        #expect(operation == "mail.threads")
        let page = try HSRWire.decode(HSRMail.Threads.self, from: payload)
        #expect(page.query == "project")
        return try HSRWire.encode(page.query)
      })
    let modules = HSRPluginModuleSession(known: [:])
    var options = HSRMail.Threads()
    options.query = "project"
    let request = try HSRRemoteCall.request(
      plugin: "HSR", operation: "mail.threads", payload: HSRWire.encode(HSRWire.encode(options)), appID: "mail")
    let permitted = router.respond(to: request, fromApp: "mail", plugins: modules)
    let answer = try HSRWire.decode(Data.self, from: HSRRemoteCall.payload(of: permitted))
    #expect(try HSRWire.decode(String.self, from: answer) == options.query)
    for requester: String? in [nil, "another-app"] {
      let denied = router.respond(to: request, fromApp: requester, plugins: modules)
      #expect(throws: HSRPluginCallError.self) { try HSRRemoteCall.payload(of: denied) }
    }
  }

  @Test("A plugin cannot forward Mail calls or run a command as Mail")
  func relay() throws {
    let router = HSRCapabilityRouter(
      workFolder: FileManager.default.temporaryDirectory, timeoutSeconds: 5,
      relay: { _, _ in Issue.record("Forwarded a Mail request"); return Data() })
    let modules = HSRPluginModuleSession(known: [:])
    let forwarded = try HSRRemoteCall.request(
      plugin: "mail", operation: "mailbox", payload: HSRWire.encode(true), appID: nil, on: "other")
    let program = try HSRRemoteCall.request(
      plugin: "HSR", operation: "process.run",
      payload: HSRWire.encode(HSRProcessRequest(executable: "echo", arguments: [])), appID: nil)
    for request in [forwarded, program] {
      let answer = router.respond(to: request, fromApp: "mail", plugins: modules)
      #expect(throws: HSRPluginCallError.self) { try HSRRemoteCall.payload(of: answer) }
    }
  }
}

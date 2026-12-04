#if os(macOS) || os(Linux)
import Foundation
import Testing

@testable import HarmonyHSR

/// Which callers a host passes an ACS operation on for.
@Suite("Who reaches a computer's ACS operations")
struct ACSPluginAccessTests {
  /// A host that answers every App data operation it passes on with the App
  /// and operation it passed, or records an issue when `refusing`.
  private func router(refusing: Bool) -> HSRCapabilityRouter {
    HSRCapabilityRouter(
      workFolder: FileManager.default.temporaryDirectory, timeoutSeconds: 1,
      appData: { app, operation, _ in
        if refusing { Issue.record("\(operation) was passed on for \(app)") }
        return try HSRWire.encode("\(app) \(operation)")
      })
  }

  private func request(_ operation: String, appID: String?) throws -> Data {
    try HSRRemoteCall.request(plugin: "HSR", operation: operation, payload: HSRWire.encode([String]()), appID: appID)
  }

  @Test(
    "a script, and a request another machine forwarded, reach no ACS operation, whatever App they name",
    arguments: [nil, "acs", "notes"] as [String?])
  func scriptsAreRefused(appID: String?) throws {
    let router = router(refusing: true)
    for operation in ["acs.health", "acs.instances.stop", "acs.secrets.reveal"] {
      let answer = router.respond(to: try request(operation, appID: appID))
      #expect(throws: HSRPluginCallError.self) { try HSRRemoteCall.payload(of: answer) }
    }
  }

  @Test(
    "another App's plugin reaches no ACS operation, whatever App its request names",
    arguments: ["notes", "ACS", "acs.", ""], [nil, "acs"] as [String?])
  func otherAppsAreRefused(app: String, appID: String?) throws {
    let answer = router(refusing: true).respond(
      to: try request("acs.health", appID: appID), fromApp: app, plugins: HSRPluginModuleSession(known: [:]))
    #expect(throws: HSRPluginCallError.self) { try HSRRemoteCall.payload(of: answer) }
  }

  @Test(
    "the ACS App's plugin reaches ACS operations, passed on as the ACS App's whatever its request names",
    arguments: [nil, "acs", "notes"] as [String?])
  func theACSPluginIsServed(appID: String?) throws {
    let answer = router(refusing: false).respond(
      to: try request("acs.health", appID: appID), fromApp: "acs", plugins: HSRPluginModuleSession(known: [:]))
    // The answer carries the connection's own bytes, as the ACS module reads them.
    let passed = try HSRWire.decode(Data.self, from: try HSRRemoteCall.payload(of: answer))
    let said = try HSRWire.decode(String.self, from: passed)
    #expect(said == "acs acs.health")
  }

  @Test("a host with no connection for App data serves no ACS operation, even to the ACS App's plugin")
  func hostWithoutConnectionRefuses() throws {
    let router = HSRCapabilityRouter(workFolder: FileManager.default.temporaryDirectory, timeoutSeconds: 1)
    let answer = router.respond(
      to: try request("acs.health", appID: "acs"), fromApp: "acs", plugins: HSRPluginModuleSession(known: [:]))
    #expect(throws: HSRPluginCallError.self) { try HSRRemoteCall.payload(of: answer) }
  }
}
#endif

import Foundation
import Testing
@testable import HarmonyHSR

@Suite("Harmony script capabilities")
struct ScriptCapabilityTests {
  @Test(arguments: [
    "cloud.perform", "reviews.list", "reviews.read", "reviews.request", "serviceHooks.list", "serviceHooks.read",
  ])
  func localCallsOnly(_ operation: String) throws {
    let payload = try HSRWire.encode(["value"])
    let modules = HSRPluginModuleSession(known: [:])
    let router = HSRCapabilityRouter(
      workFolder: FileManager.default.temporaryDirectory, timeoutSeconds: 5,
      botData: { _ in Issue.record("Unexpected bot operation"); return Data() },
      appData: { app, name, request in
        #expect(app.isEmpty)
        #expect(name == operation)
        #expect(request == payload)
        return payload
      },
      relay: { _, _ in Issue.record("Unexpected remote operation"); return Data() })
    let request = try HSRRemoteCall.request(plugin: "HSR", operation: operation, payload: payload, appID: nil)
    #expect(try HSRRemoteCall.payload(of: router.respond(to: request, fromApp: nil, plugins: modules)) == payload)
    let forwarded = HSRCapabilityRouter(
      workFolder: FileManager.default.temporaryDirectory, timeoutSeconds: 5,
      appData: { _, _, _ in Issue.record("Unexpected forwarded operation"); return payload })
    let another = try HSRRemoteCall.request(
      plugin: "HSR", operation: operation, payload: payload, appID: nil, on: "another")
    let forged = try HSRRemoteCall.request(
      plugin: "HSR", operation: operation, payload: payload, appID: "another")
    for result in [
      router.respond(to: another, fromApp: nil, plugins: modules),
      router.respond(to: request, fromApp: "another", plugins: modules),
      router.respond(to: forged, fromApp: nil, plugins: modules),
      forwarded.respond(to: request, fromApp: nil, plugins: modules),
    ] {
      #expect(throws: HSRPluginCallError.self) { try HSRRemoteCall.payload(of: result) }
    }
  }
}

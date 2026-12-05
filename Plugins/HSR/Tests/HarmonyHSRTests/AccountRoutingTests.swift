import Foundation
import Testing

@testable import HarmonyHSR

@Suite("Alight Account capabilities")
struct AccountRoutingTests {
  @Test("Seat queries carry a typed category and cursor only through the account plugin")
  func seats() throws {
    var query = HSRAlight.Seats()
    query.organization = "o-11111111111111111111"
    query.kind = .agent
    query.after = "a-22222222222222222222"
    query.limit = 4
    let expected = query
    let router = HSRCapabilityRouter(
      workFolder: FileManager.default.temporaryDirectory, timeoutSeconds: 5,
      appData: { app, operation, payload in
        #expect(app == "alight-account")
        #expect(operation == "alightAccount.seats")
        #expect(try HSRWire.decode(HSRAlight.Seats.self, from: payload) == expected)
        return try HSRWire.encode([HSRAlightSeat(
          id: "a-33333333333333333333", organization: expected.organization, kind: expected.kind,
          name: "Build", role: "member", state: "active")])
      })
    let request = try HSRRemoteCall.request(
      plugin: "HSR", operation: "alightAccount.seats", payload: HSRWire.encode(HSRWire.encode(query)),
      appID: "alight-account")
    let plugins = HSRPluginModuleSession(known: [:])
    let denied = router.respond(to: request, fromApp: nil, plugins: plugins)
    #expect(throws: HSRPluginCallError.self) { try HSRRemoteCall.payload(of: denied) }
    let permitted = router.respond(to: request, fromApp: "alight-account", plugins: plugins)
    let reply = try HSRWire.decode(Data.self, from: HSRRemoteCall.payload(of: permitted))
    let seats = try HSRWire.decode([HSRAlightSeat].self, from: reply)
    #expect(seats.first?.organization == query.organization)
    #expect(seats.first?.kind == .agent)
  }

  @Test("Only the loaded Alight Account plugin may access the native client")
  func origin() throws {
    let router = HSRCapabilityRouter(
      workFolder: FileManager.default.temporaryDirectory, timeoutSeconds: 5,
      appData: { app, operation, payload in
        #expect(app == "alight-account")
        #expect(operation == "alightAccount.organizations")
        let page = try HSRWire.decode(HSRAlight.Organizations.self, from: payload)
        #expect(page.limit == 24)
        return try HSRWire.encode(page.limit)
      })
    let plugins = HSRPluginModuleSession(known: [:])
    var options = HSRAlight.Organizations()
    options.limit = 24
    let forged = try HSRRemoteCall.request(
      plugin: "HSR", operation: "alightAccount.organizations", payload: HSRWire.encode(HSRWire.encode(options)),
      appID: "alight-account")
    for requester: String? in [nil, "another-app"] {
      let denied = router.respond(to: forged, fromApp: requester, plugins: plugins)
      #expect(throws: HSRPluginCallError.self) { try HSRRemoteCall.payload(of: denied) }
    }
    let permitted = router.respond(to: forged, fromApp: "alight-account", plugins: plugins)
    let reply = try HSRWire.decode(Data.self, from: HSRRemoteCall.payload(of: permitted))
    #expect(try HSRWire.decode(Int.self, from: reply) == 24)
  }

  @Test("The account plugin cannot invoke another plugin, forward a request or run a command")
  func isolation() throws {
    let router = HSRCapabilityRouter(
      workFolder: FileManager.default.temporaryDirectory, timeoutSeconds: 5,
      relay: { _, _ in Issue.record("Forwarded an Alight Account call"); return Data() })
    let plugins = HSRPluginModuleSession(known: [:])
    let forwarded = try HSRRemoteCall.request(
      plugin: "alight-account", operation: "list", payload: HSRWire.encode(true), appID: nil, on: "other")
    let host = try HSRRemoteCall.request(
      plugin: "HSR", operation: "alightAccount.list", payload: HSRWire.encode(true), appID: nil, on: "other")
    let process = try HSRRemoteCall.request(
      plugin: "HSR", operation: "process.run",
      payload: HSRWire.encode(HSRProcessRequest(executable: "echo", arguments: [])), appID: nil)
    let nested = try HSRRemoteCall.request(plugin: "acs", operation: "identity", payload: Data(), appID: nil)
    for request in [forwarded, host, process, nested] {
      let denied = router.respond(to: request, fromApp: "alight-account", plugins: plugins)
      #expect(throws: HSRPluginCallError.self) { try HSRRemoteCall.payload(of: denied) }
    }
    #expect(throws: HSRPluginCallError.self) { try HSRRemoteCall.payload(of: router.respond(to: forwarded)) }
  }
}

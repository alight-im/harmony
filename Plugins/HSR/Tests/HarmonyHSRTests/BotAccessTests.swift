import Foundation
import HarmonyHSR
import Testing

struct BotAccessTests {
  @Test func localScriptMayDelegateWhileAppsAndRelaysCannot() throws {
    let schedule = HSRBotSchedule.daily(hour: 7, minute: 30, timeZone: "Europe/Paris")
    let request = HSRBotAction.start(name: "Brief", instructions: "Summarize", schedule: schedule)
    let router = HSRCapabilityRouter(workFolder: FileManager.default.temporaryDirectory, timeoutSeconds: 1,
      botData: { bytes in
        let action = try JSONDecoder().decode(HSRBotAction.self, from: bytes)
        guard case let .start(_, _, when) = action else { throw HSRCapabilityError.appDataUnavailable }
        #expect(when == schedule)
        return try JSONEncoder().encode("accepted")
      }, relay: { _, _ in Issue.record("Private task reached another machine"); return Data() })
    func call(app: String? = nil, machine: String? = nil) throws -> String {
      let bytes = try HSRRemoteCall.request(plugin: "HSR", operation: "bots.perform",
        payload: JSONEncoder().encode(request), appID: app, on: machine)
      return try JSONDecoder().decode(String.self, from: HSRRemoteCall.payload(of: router.respond(to: bytes)))
    }
    #expect(try call() == "accepted")
    #expect(throws: HSRPluginCallError.self) { try call(app: "notes") }
    #expect(throws: HSRPluginCallError.self) { try call(machine: "other") }

    let receivingHost = HSRCapabilityRouter(workFolder: FileManager.default.temporaryDirectory, timeoutSeconds: 1,
      appData: { _, _, _ in Issue.record("Forwarded request reached private Bot data"); return Data() })
    let forwarded = try HSRRemoteCall.request(plugin: "HSR", operation: "bots.perform",
      payload: JSONEncoder().encode(request), appID: nil)
    #expect(throws: HSRPluginCallError.self) {
      try HSRRemoteCall.payload(of: receivingHost.respond(to: forwarded))
    }
  }
}

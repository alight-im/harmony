#if os(macOS) || os(Linux)
import Foundation
import HSRAppPackage
import HSRScriptInterfaceExtraction
import Testing
@testable import HarmonyHSR

@Suite struct AlarmCapabilityTests {
  @Test func installedModuleExposesAllSixActionsOnlyLocally() throws {
    let file = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent().appending(path: "Sources/HarmonyHSR/HSRClock/Alarms.swift")
    let source = try String(contentsOf: file, encoding: .utf8)
    let interface = try ScriptInterfaceExtractor(app: "clock", module: "HSRClock")
      .extract(sources: [(file.path, source)]).interface
    #expect(Set(interface.functions.map(\.operation)) == ["list", "create", "edit", "disable", "enable", "delete"])
    #expect(interface.functions.allSatisfy { $0.machine == nil })
    let alarm = try #require(interface.types.first { $0.name == "HSRClock.Alarm" })
    guard case .request(let fields) = alarm.kind else {
      Issue.record("Clock needs typed, order-independent alarm fields")
      return
    }
    #expect(Set(fields.map(\.name)) == ["label", "at", "weekly", "enabled", "mission", "qrDigest"])
  }

  @Test func rejectsUnhashedQRMissionsBeforeTransmission() throws {
    var alarm = HSRClock.Alarm()
    alarm.mission = .qrCode
    alarm.qrDigest = "invalid"
    #expect(throws: (any Error).self) { try HSRWire.encode(HSRClockRequest(alarm: alarm)) }
    let digest = String(repeating: "ab", count: 32)
    alarm.qrDigest = digest
    let request = try HSRWire.decode(HSRClockRequest.self, from: HSRWire.encode(HSRClockRequest(alarm: alarm)))
    #expect(request.alarm?.mission == .qrCode)
    #expect(request.alarm?.qrDigest == digest)
    alarm.mission = .remove
    #expect(throws: (any Error).self) { try HSRWire.encode(HSRClockRequest(alarm: alarm)) }
  }

  @Test func authenticatedLocalClockPluginAloneCanRequestAlarms() throws {
    let router = HSRCapabilityRouter(
      workFolder: .temporaryDirectory, timeoutSeconds: 1, botData: { $0 },
      appData: { app, operation, _ in try HSRWire.encode(app + "." + operation) }, runsPrograms: false)
    let modules = HSRPluginModuleSession(known: [:])
    let request = try HSRRemoteCall.request(plugin: "HSR", operation: "clock.enable",
      payload: HSRWire.encode(HSRClockRequest(ids: [UUID().uuidString])), appID: "clock")
    for caller in [nil, "notes", "acs"] as [String?] {
      let response = router.respond(to: request, fromApp: caller, plugins: modules)
      #expect(throws: HSRPluginCallError.self) { try HSRRemoteCall.payload(of: response) }
    }
    let accepted = router.respond(to: request, fromApp: "clock", plugins: modules)
    let payload = try HSRRemoteCall.payload(of: accepted)
    #expect(try HSRWire.decode(String.self, from: payload) == "clock.clock.enable")
    let forwarded = HSRCapabilityRouter(workFolder: .temporaryDirectory, timeoutSeconds: 1,
      appData: { _, _, data in data }, runsPrograms: false)
    let denied = forwarded.respond(to: request, fromApp: "clock", plugins: modules)
    #expect(throws: HSRPluginCallError.self) { try HSRRemoteCall.payload(of: denied) }
  }
}
#endif

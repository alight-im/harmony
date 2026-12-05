import ACSResponses
import Foundation
import HSRCloudPlugins
import HarmonyHSR
import Testing

@Suite struct SharedEntryPluginTests {
  @Test func onlyNamedEntryActionsReachTheHost() throws {
    let id = String(repeating: "1", count: 32)
    for action in HSRACSEntryAction.allCases {
      #expect(try ACSPlugin.validate("fleet.entry", .init(state: action.rawValue)) == nil)
      #expect(try ACSPlugin.validate("fleet.entry", .init(region: "eu-west-3", id: id, state: action.rawValue, name: id)) == nil)
    }
    for bad in [HSRACSRequest(state: "../hosts"), .init(state: "remove"), .init(state: "status", name: id),
                .init(id: id, state: "publish", name: "/"), .init(state: "prepare", payload: "extra")] {
      #expect(throws: (any Error).self) { try ACSPlugin.validate("fleet.entry", bad) }
    }
  }
}

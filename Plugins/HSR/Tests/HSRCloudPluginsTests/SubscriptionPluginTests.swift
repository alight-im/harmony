import Foundation
import HSRCloudPlugins
import HarmonyHSR
import Testing

@Suite struct SubscriptionPluginTests {
  @Test func namedOperationsCarryOnlyTheSelectedRegionAndTypedArguments() throws {
    let binding = HSRACSRequest(region: "eu-west-3", id: "sa-mail", previousMailAccount: "sa-old")
    let revoke = HSRACSRequest(region: "eu-west-3", id: "subscriber", subscriptionPlan: .cloud)
    let grant = HSRACSRequest(
      region: "eu-west-3", id: "subscriber", subscriptionPlan: .cloud, subscriptionExpiry: "2099-01-02T03:04:05Z")
    #expect(binding.previousMailAccount == "sa-old")
    #expect(revoke.subscriptionPlan == .cloud)
    #expect(grant.subscriptionExpiry == "2099-01-02T03:04:05Z")
    for (name, request) in [
      ("mail.status", HSRACSRequest()), ("mail.bindService", binding),
      ("subscriptions.grant", grant), ("subscriptions.revoke", revoke),
    ] {
      let payload = try ACSPlugin.handle(name, payload: HSRWire.encode(request)) { operation, input in
        #expect(operation == name)
        return try HSRWire.encode(input)
      }
      let input = try HSRWire.decode(HSRACSRequest.self, from: payload)
      #expect(input == request)
      #expect(try ACSPlugin.validate(name, input) == nil)
    }
  }

  @Test func rejectsInvalidSubscriptionActionsBeforeCallingTheHost() throws {
    for name in ["subscriptions.grant", "subscriptions.revoke", "mail.bindService"] {
      let input = HSRACSRequest(id: "../different")
      #expect(throws: CloudCommandError.self) {
        try ACSPlugin.handle(name, payload: HSRWire.encode(input)) { _, _ in
          Issue.record("Invalid target reached the tunnel")
          return Data()
        }
      }
    }
  }
}

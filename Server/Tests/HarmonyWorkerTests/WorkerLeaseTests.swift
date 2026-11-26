import HarmonyCore
@testable import HarmonyWorker
import Testing

/// A live reply's lease never runs out: it is renewed several times within
/// the expiry, whatever the configuration says (docs/DATA.md, Worker).
@Suite("Worker leases")
struct WorkerLeaseTests {
  @Test("the server's defaults renew a lease three times within its expiry")
  func defaultsRenewInTime() {
    let configuration = WorkerConfiguration(
      instance: "a", liveMembers: { ["a"] }, profile: { _, _ in AgentProfile(model: WorkerRig.model) })
    #expect(configuration.renewalInterval * 3 <= .milliseconds(configuration.leaseExpiry))
  }

  @Test("a renewal set longer than the expiry is cut to a third of it")
  func longRenewalIsCut() {
    let configuration = WorkerConfiguration(
      instance: "a", liveMembers: { ["a"] }, profile: { _, _ in AgentProfile(model: WorkerRig.model) },
      leaseRenewal: .seconds(5), leaseExpiry: 4_500)
    #expect(configuration.renewalInterval == .milliseconds(1_500))
  }
}

@testable import HarmonyHSR
import Testing

@Test func cairnTrafficNamesOnlyTheReportAndPage() throws {
  let call = try HSRCallRecorder.call { try HSRCairn.traffic(page: 2, on: "work") }
  let host = try HSRWire.decode(HSRHostRequest.self, from: call.request)
  let input = try HSRWire.decode(HSRPackageRequest.self, from: host.payload)
  #expect(host.plugin == "cairn")
  #expect(host.operation == "traffic")
  #expect(call.machine == "work")
  #expect(input.page == 2)
  #expect(input.arguments == nil)
  #expect(input.package == nil)
  #expect(input.product == nil)
}

import Foundation
import HSRCloudPlugins
import HarmonyHSR
import Testing

@Suite struct RegionLaunchPluginTests {
  static let fingerprint = String(repeating: "b", count: 64)
  static let target = "ap-northeast-2"
  static let machine = "acs.ap-northeast-2.control-plane.abc"
  static let release = "r-1234567890abcdef"
  static let operation = "fop-12345678-9ab"
  static let path = "v1/fleet/regions/ap-northeast-2/first-launch"
  static let receipt = Data("""
    {"id":"\(operation)","kind":"launch-region","target":"\(machine)",
     "state":"running","steps":[],"started":"2026-12-30T00:00:00Z"}
    """.utf8)

  @Test func quoteApprovalAndProgressUseOnlyTheirNamedRoutes() async throws {
    let request = HSRACSRequest(region: "eu-west-3", id: Self.target, version: Self.release, launchRole: .controlPlane)
    let preview = try #require(try ACSPlugin.validate("fleet.planRegionLaunch", request))
    let quote = try await preview.perform(request) { method, path, query, body in
      #expect(method == "GET")
      #expect(path == Self.path)
      #expect(query == ["role": "control-plane", "release": Self.release])
      #expect(body == nil)
      return Data("""
        {"region":"\(Self.target)","role":"control-plane","machine":"\(Self.machine)",
         "release":"\(Self.release)","zone":"ap-northeast-2b","types":["c7g.large"],
         "rootGiB":8,"dataGiB":16,"spotHourlyUSD":0.0123,"fingerprint":"\(Self.fingerprint)"}
        """.utf8)
    }
    let plan = try HSRWire.decode(HSRACSRegionLaunch.self, from: quote)
    #expect(plan.spotHourlyUSD == 0.0123)
    let denied = HSRACSRequest(region: request.region, launchPlan: plan, promote: false)
    #expect(throws: (any Error).self) { try ACSPlugin.validate("fleet.launchRegion", denied) }
    let approval = HSRACSRequest(region: request.region, launchPlan: plan, promote: true)
    let launch = try #require(try ACSPlugin.validate("fleet.launchRegion", approval))
    let started = try await launch.perform(approval) { method, path, query, body in
      #expect(method == "POST")
      #expect(path == Self.path)
      #expect(query.isEmpty)
      let data = try #require(body)
      let text = String(decoding: data, as: UTF8.self)
      #expect(text == """
        {"fingerprint":"\(plan.fingerprint)","promote":true,"release":"\(Self.release)","role":"control-plane"}
        """)
      return Self.receipt
    }
    let operation = try HSRWire.decode(HSRACSFleetOperation.self, from: started)
    #expect(operation.id == Self.operation)
    let status = HSRACSRequest(region: request.region, id: operation.id)
    let poll = try #require(try ACSPlugin.validate("fleet.operation", status))
    let result = try await poll.perform(status) { method, path, query, body in
      #expect(method == "GET" && path == "v1/fleet/operations/\(Self.operation)")
      #expect(query.isEmpty && body == nil)
      return Self.receipt
    }
    #expect(try HSRWire.decode(HSRACSFleetOperation.self, from: result) == operation)
  }

  @Test func rejectsUnreviewedAndInvalidRequests() throws {
    let target = HSRACSRequest(id: "..", version: Self.release, launchRole: .worker)
    #expect(throws: (any Error).self) { try ACSPlugin.validate("fleet.planRegionLaunch", target) }
    #expect(throws: (any Error).self) { try ACSPlugin.validate("fleet.launchRegion", HSRACSRequest(promote: true)) }
    #expect(throws: (any Error).self) { try ACSPlugin.validate("fleet.operation", HSRACSRequest(id: "fop-../../")) }
  }
}

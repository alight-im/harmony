import Foundation
import HarmonyHSR
import HSRCloudPlugins
import Testing

@Suite struct RegionPreparationPluginTests {
  static let target = "ap-northeast-2"
  static let image = "ami-0123456789abcdef0"
  static let account = String(repeating: "a", count: 32)
  static let zone = String(repeating: "b", count: 32)

  @Test(arguments: [false, true])
  func credentialsNeverCrossTheTypedPreparationBoundary(pinned: Bool) async throws {
    let request = HSRACSRequest(region: "eu-west-3", id: Self.target,
      name: pinned ? Self.account : nil, image: pinned ? Self.image : nil, zone: pinned ? Self.zone : nil)
    let action = try #require(try ACSPlugin.validate("fleet.prepareRegion", request))
    let response = try await action.perform(request) { method, path, query, body in
      #expect(path == "v1/fleet/regions/\(Self.target)/prepare" && method == "POST" && query.isEmpty)
      let fields = try JSONDecoder().decode([String: String].self, from: #require(body))
      #expect(fields == (pinned ? ["zone": Self.zone, "account": Self.account, "image": Self.image] : [:]))
      return Data("""
        {"region":"\(Self.target)","zone":"\(Self.target)d","image":"\(Self.image)","control":"\(Self.target).alight.im",
         "account":"account-\(Self.target).alight.im","adopted":false,"extra":"private-field"}
        """.utf8)
    }
    let report = try HSRWire.decode(HSRACSRegionPreparation.self, from: response)
    #expect(report.region == Self.target && !report.adopted)
    #expect(!String(decoding: response, as: UTF8.self).contains("private-field"))
    await #expect(throws: (any Error).self) {
      try await action.perform(request) { _, _, _, _ in
        throw CloudCommandError.missingArgument("direct owner")
      }
    }
  }

  @Test func invalidAuthorityAndUnexpectedOptionsFailBeforeDispatch() throws {
    for invalid in [HSRACSRequest(id: "../eu"), .init(id: Self.target, image: "ami-x"),
                    .init(id: Self.target, zone: Self.zone), .init(id: Self.target, name: Self.account),
                    .init(id: Self.target, userData: "arbitrary"), .init(id: Self.target, promote: true)] {
      #expect(throws: (any Error).self) { try ACSPlugin.validate("fleet.prepareRegion", invalid) }
    }
  }
}

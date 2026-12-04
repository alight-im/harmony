#if os(macOS) && canImport(ACSSDK)
import ACSSDK
import Foundation
import HarmonyHSR
import Testing

@testable import HarmonyTunnelAgent

struct ControlPlaneTests {
  @Test func theHostCredentialOnlyServesItsConfiguredHarmonyOwner() throws {
    let environment = ["ACS_HARMONY_OWNER": "work", "ACS_ACCOUNT": "work-account", "ACS_ADDRESS": endpoint.absoluteString]
    _ = try ACSOperations(workFolder: .temporaryDirectory, owner: "work", environment: environment)
    #expect(throws: (any Error).self) {
      try ACSOperations(workFolder: .temporaryDirectory, owner: "personal", environment: environment)
    }
    var ambiguous = environment
    ambiguous["ACS_TOKEN"] = UUID().uuidString
    #expect(throws: (any Error).self) {
      try ACSOperations(workFolder: .temporaryDirectory, owner: "work", environment: ambiguous)
    }
  }

  @Test func certificatesUseProjectPagesAndOnlyReturnPublicFields() async throws {
    let claim = #"{"id":"d1","name":"example.org","project":"p","status":"verified","token":"hidden","key":"private"}"#
    let host = ACSOperations(endpoint: endpoint, workFolder: .temporaryDirectory) { _ in
      ACS { method, path, query, body in
        if method == "GET" {
          #expect(path == "v1/domains" && query["project"] == "p" && query["offset"] == "8")
          return (200, Data(#"{"items":[\#(claim)],"total":12,"nextOffset":9}"#.utf8))
        }
        #expect(method == "PATCH" && path == "v1/domains/d1")
        let bytes = try #require(body)
        let change = try JSONDecoder().decode([String: Bool].self, from: bytes)
        #expect(change["autoRenew"] == true)
        return (200, Data(claim.utf8))
      }
    }
    let payload = try HSRWire.encode(HSRACSRequest(project: "p", limit: 1, offset: 8))
    let response = try await host.perform("acs.certificates.list", payload: payload)
    let page = try HSRWire.decode(HSRACSCertificatePage.self, from: response)
    #expect(page.items.first?.id == "d1" && page.nextOffset == 9)
    #expect(!String(decoding: response, as: UTF8.self).contains("hidden"))
    #expect(!String(decoding: response, as: UTF8.self).contains("private"))
    let enable = try HSRWire.encode(HSRACSRequest(id: "d1"))
    let updated = try await host.perform("acs.certificates.enable", payload: enable)
    #expect(try HSRWire.decode(HSRACSCertificate.self, from: updated) == page.items.first)
  }

  private let endpoint = URL(string: "https://control.example")!

  @Test func resolvesAnAdvertisedRegionAndPassesLogCursors() async throws {
    let host = ACSOperations(endpoint: endpoint, workFolder: .temporaryDirectory) { origin in
      ACS { method, path, query, _ in
        #expect(method == "GET")
        if path == "v1/system/regions" {
          #expect(origin == endpoint)
          return (200, Data(#"{"items":[{"name":"west","controlPlane":"https://west.example"}]}"#.utf8))
        }
        #expect(origin.host == "west.example")
        #expect(path == "v1/logs/services/web")
        #expect(query["after"] == "17" && query["tail"] == "4" && query["filter"] == "ready")
        return (200, Data(#"{"events":[{"seq":18,"at":"2026-01-01T04:30:01Z","line":"ready"}],"next":20}"#.utf8))
      }
    }
    let input = HSRACSRequest(region: "west", limit: 4, stream: "services/web", filter: "ready", after: 17)
    let bytes = try await host.perform("acs.logs.page", payload: HSRWire.encode(input))
    let page = try HSRWire.decode(HSRACSLogPage.self, from: bytes)
    #expect(page.events.map(\.line) == ["ready"] && page.next == 20)
    let unknown = try HSRWire.encode(HSRACSRequest(region: "unpublished"))
    await #expect(throws: (any Error).self) { try await host.perform("acs.health", payload: unknown) }
  }

  @Test func refusesArbitraryOriginsAndEmptyDeploymentTargets() async throws {
    let host = ACSOperations(endpoint: endpoint, workFolder: .temporaryDirectory) { _ in
      ACS { _, _, _, _ in
        Issue.record("An invalid request reached the transport")
        throw ACS.Failure.invalidRequest
      }
    }
    let requests = [
      ("acs.health", HSRACSRequest(region: "https://other.example")),
      ("acs.raw", HSRACSRequest(path: "https://other.example/v1/status", method: "GET")),
      ("acs.raw", HSRACSRequest(path: "v1/%2e%2e/status", method: "GET")),
      ("acs.rollouts.deploy", HSRACSRequest(name: "web", version: "release", machines: [])),
    ]
    for (operation, input) in requests {
      let payload = try HSRWire.encode(input)
      await #expect(throws: (any Error).self) { try await host.perform(operation, payload: payload) }
    }
  }

  @Test func downloadsBinaryFilesInsideWorkAndBuildsShareLinks() async throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
    let content = Data([0, 0xff, 2, 0])
    let host = ACSOperations(endpoint: endpoint, workFolder: root) { _ in
      ACS { method, path, _, _ in
        if method == "POST" {
          #expect(path == "v1/storage/vaults/v/share/a")
          return (201, Data(#"{"url":"v1/storage/shared/abc","expires":1800000000}"#.utf8))
        }
        #expect(path == "v1/storage/vaults/v/files/a")
        return (200, content)
      }
    }
    let payload = try HSRWire.encode(HSRACSRequest(vault: "v", path: "a", localPath: "out/a"))
    let downloaded = try await host.perform("acs.files.download", payload: payload)
    #expect(try HSRWire.decode(HSRACSDownload.self, from: downloaded).bytes == content.count)
    #expect(try Data(contentsOf: root.appending(path: "out/a")) == content)
    let share = try await host.perform("acs.files.share", payload: payload)
    #expect(try HSRWire.decode(HSRACSShareLink.self, from: share).url == "https://control.example/v1/storage/shared/abc")
    try FileManager.default.removeItem(at: root)
  }

  @Test func aRefusalNeverEchoesTheResponseBody() async throws {
    let privateText = UUID().uuidString
    let host = ACSOperations(endpoint: endpoint, workFolder: .temporaryDirectory) { _ in
      ACS { _, _, _, _ in (403, Data(privateText.utf8)) }
    }
    let payload = try HSRWire.encode(HSRACSRequest(path: "v1/iam/whoami", method: "GET"))
    do {
      _ = try await host.perform("acs.raw", payload: payload)
      Issue.record("ACS denial was treated as successful")
    } catch {
      #expect(!error.localizedDescription.contains(privateText))
      #expect(error.localizedDescription.contains("403"))
    }
  }

  @Test func aDenialCarriesTheControlPlanesReason() async throws {
    let body = Data(#"{"error":{"code":"forbidden","message":"arn:p may not perform iam:GetUser on arn:u (no policy allows iam:GetUser on arn:u)"}}"#.utf8)
    let host = ACSOperations(endpoint: endpoint, workFolder: .temporaryDirectory) { _ in
      ACS { _, _, _, _ in (403, body) }
    }
    let payload = try HSRWire.encode(HSRACSRequest(path: "v1/iam/whoami", method: "GET"))
    do {
      _ = try await host.perform("acs.raw", payload: payload)
      Issue.record("ACS denial was treated as successful")
    } catch {
      #expect(error.localizedDescription.hasPrefix("Access denied: arn:p may not perform iam:GetUser on arn:u"))
      #expect(error.localizedDescription.hasSuffix("(HTTP 403 forbidden)"))
    }
  }

  @Test func applyingAPlanReadsTheWorkFolderWithoutWritingToACS() async throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
    let host = ACSOperations(endpoint: endpoint, workFolder: root) { _ in
      ACS { method, path, _, _ in
        #expect(method == "GET" && path == "v1/iam/projects")
        return (200, Data(#"{"items":[]}"#.utf8))
      }
    }
    try Data(#"{"resources":[{"kind":"project","name":"example"}]}"#.utf8).write(to: root.appending(path: "plan"))
    let input = try HSRWire.encode(HSRACSRequest(localPath: "plan", dryRun: true))
    let answer = try await host.perform("acs.apply", payload: input)
    let result = try HSRWire.decode(HSRACSApplyResult.self, from: answer)
    #expect(result.succeeded && !result.lines.isEmpty)
    try FileManager.default.removeItem(at: root)
  }

  @Test func readsOneMachineReportAtScale() async throws {
    let host = ACSOperations(endpoint: endpoint, workFolder: .temporaryDirectory) { _ in
      ACS { method, path, _, _ in
        guard method == "GET", path == "v1/fleet/rollouts/web/reports/selected" else {
          throw ACS.Failure.invalidRequest
        }
        return (200, Data(#"{"machine":"selected","component":"web","release":"r","state":"complete","updated":"2026-01-01T04:30:01Z"}"#.utf8))
      }
    }
    let payload = try HSRWire.encode(HSRACSRequest(id: "selected", name: "web"))
    let requests = 1_000
    let elapsed = try await ContinuousClock().measure {
      for _ in 0..<requests {
        let data = try await host.perform("acs.rollouts.report", payload: payload)
        let report = try HSRWire.decode(HSRACSReport.self, from: data)
        #expect(report.machine == "selected")
      }
    }
    print("Read \(requests) individual ACS rollout reports through HSR in \(elapsed)")
  }
}
#endif

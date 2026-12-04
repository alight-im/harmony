import Foundation
import Testing

@testable import HarmonyApp

@Suite("ServerEndpoint")
struct ServerEndpointTests {
  @Test("a host and a port in range can be dialed")
  func valid() {
    #expect(ServerEndpoint(host: "harmony.example", port: 4433, trustRoots: nil).isValid)
  }

  @Test("an empty host or a port out of range cannot")
  func invalid() {
    #expect(!ServerEndpoint(host: "", port: 4433, trustRoots: nil).isValid)
    #expect(!ServerEndpoint(host: "harmony.example", port: 0, trustRoots: nil).isValid)
    #expect(!ServerEndpoint(host: "harmony.example", port: 70000, trustRoots: nil).isValid)
  }

  @Test("sync.<domain> maps to HTTPS regardless of case or whitespace")
  func filesBaseForSyncHosts() {
    #expect(
      ServerEndpoint(host: "sync.harmony.alight.im", port: 4433, trustRoots: nil).filesBase
        == URL(string: "https://harmony.alight.im")!)
    #expect(
      ServerEndpoint(host: " Sync.Harmony.Alight.im ", port: 4433, trustRoots: nil).filesBase
        == URL(string: "https://harmony.alight.im")!)
    let service = ServerEndpoint(host: "harmony.alight.im", port: 4433, trustRoots: nil)
    #expect(service.syncHost == "sync.harmony.alight.im")
    #expect(service.filesBase == URL(string: "https://harmony.alight.im")!)
    #expect(ServerEndpoint(host: "localhost", port: 4433, trustRoots: nil).syncHost == "localhost")
    #expect(
      ServerEndpoint(host: "localhost", port: 4433, trustRoots: nil).filesBase
        == URL(string: "http://localhost:3000")!)
  }
}

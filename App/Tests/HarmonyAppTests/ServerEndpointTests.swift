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
}

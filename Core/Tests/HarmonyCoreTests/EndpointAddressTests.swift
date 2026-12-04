import AI
import Foundation
import Testing

@testable import HarmonyCore

/// What a custom endpoint's address may be and which requests it allows
/// (docs/apps Data, Custom endpoints).
@Suite("Custom endpoint addresses")
struct EndpointAddressTests {
  @Test("an address is read as typed", arguments: [
    ("127.0.0.1:1976", "http://127.0.0.1:1976/v1"),
    ("localhost:11434/v1/", "http://localhost:11434/v1"),
    ("models.example.com", "https://models.example.com/v1"),
    ("HTTP://192.168.1.20:8000/api/v1", "http://192.168.1.20:8000/api/v1"),
    ("https://Models.Example.com:443/v1", "https://models.example.com/v1"),
    ("http://[::1]:8080", "http://[::1]:8080/v1"),
  ])
  func reading(typed: String, stored: String) throws {
    #expect(try EndpointAddress(typed).description == stored)
  }

  @Test("addresses that are refused", arguments: [
    "", "ftp://example.com", "http://user:key@example.com", "http://example.com/v1?key=a", "http://example.com/v1#a",
    "http://example.com/v1/../admin", "http://example.com/%2e%2e/admin", "http://example.com/a%2Fb",
    "http://example.com//v1", "http://169.254.169.254/latest", "http://[fe80::1]/v1", "http://[::ffff:169.254.169.254]/v1",
    "http://2852039166/v1", "http://0xa9fea9fe/v1", "http://metadata.google.internal/v1", "http://100.100.100.200/",
    "http://[fd00:ec2::254]/", "http://0.0.0.0:80/v1", "http://exa mple.com",
  ])
  func refused(typed: String) {
    #expect(throws: EndpointAddress.Refusal.self) { try EndpointAddress(typed) }
  }

  @Test("only the model list and chat completions under the address are allowed", arguments: [
    ("GET", "http://127.0.0.1:1976/v1/models", true),
    ("POST", "http://127.0.0.1:1976/v1/chat/completions", true),
    ("POST", "http://127.0.0.1:1976/v1/models", false),
    ("GET", "http://127.0.0.1:1976/v1/chat/completions", false),
    ("GET", "http://127.0.0.1:1976/health", false),
    ("GET", "http://127.0.0.1:1977/v1/models", false),
    ("GET", "http://127.0.0.1/v1/models", false),
    ("GET", "http://127.0.0.2:1976/v1/models", false),
    ("GET", "http://localhost:1976/v1/models", false),
    ("GET", "https://127.0.0.1:1976/v1/models", false),
    ("GET", "http://127.0.0.1:1976/v1/../v1/models", false),
    ("GET", "http://127.0.0.1:1976/v1/%2e%2e/v1/models", false),
    ("GET", "http://127.0.0.1:1976/v1%2Fmodels", false),
    ("GET", "http://127.0.0.1:1976/v1/models?a=b", false),
    ("GET", "http://a@127.0.0.1:1976/v1/models", false),
    ("GET", "http://127.0.0.1:1976/v1/models/", false),
    ("DELETE", "http://127.0.0.1:1976/v1/models", false),
  ])
  func permits(method: String, asked: String, allowed: Bool) throws {
    let address = try EndpointAddress("http://127.0.0.1:1976/v1")
    let url = try #require(URL(string: asked))
    #expect(address.permits(url, method: method) == allowed)
  }

  @Test("resolved addresses on a link or a cloud's metadata are refused", arguments: [
    ("169.254.169.254", true), ("169.254.0.1", true), ("fe80::1%en0", true), ("febf::1", true),
    ("::ffff:a9fe:a9fe", true), ("64:ff9b::a9fe:a9fe", true), ("fd00:ec2::254", true), ("ff02::1", true),
    ("::", true), ("0.0.0.0", true), ("not an address", true),
    ("127.0.0.1", false), ("::1", false), ("10.0.0.4", false), ("192.168.1.33", false), ("fd12:3456::1", false),
    ("2606:4700::1111", false),
  ])
  func blocked(ip: String, refused: Bool) {
    #expect(BlockedAddress.blocks(ip: ip) == refused)
  }

  @Test("an endpoint model id keeps its own slashes")
  func routes() throws {
    let route = try #require(EndpointRoute(id: "login-1/qwen/qwen3"))
    #expect(route == EndpointRoute(login: "login-1", model: "qwen/qwen3"))
    #expect(EndpointRoute(route.route) == route)
    #expect(EndpointRoute(id: "mock") == nil)
  }

  private func endpoint(set: Int64?, listed: Int64?) -> ModelEndpointRecord {
    ModelEndpointRecord(
      owner: "ada", device: "studio", endpoint: "one", name: "Studio", address: "http://127.0.0.1:1/v1",
      served: ["m"], modelContexts: listed.map { [ModelContextSize(model: "m", tokens: $0)] }, contextSize: set,
      created: 0, updated: 0)
  }

  @Test("the size the person set wins, then the listed one, then the default")
  func contextSize() {
    #expect(EndpointContext.tokens(of: "m", on: endpoint(set: 100_000, listed: 8_000)) == 100_000)
    #expect(EndpointContext.tokens(of: "m", on: endpoint(set: nil, listed: 8_000)) == 8_000)
    #expect(EndpointContext.tokens(of: "other", on: endpoint(set: nil, listed: 8_000)) == 4_096)
  }

  @Test("a small context keeps the newest words and drops tool traffic")
  func fitting() throws {
    let long = String(repeating: "word ", count: 1_000)
    let messages: [AI.Message] = [
      .user(text: long), .assistant([.text(TextPart("old answer"))]), .user(text: "earlier"), .assistant([.text(TextPart("reply"))]),
      .user(text: "now"),
    ]
    let kept = try AgentHarness.fitting(messages, instructions: "Be brief.", tokens: 1_000)
    #expect(kept == [.user(text: "earlier"), .assistant([.text(TextPart("reply"))]), .user(text: "now")])
  }

  @Test("a short message after one too long to keep is still sent")
  func shortAfterTooLong() throws {
    let long = String(repeating: "word ", count: 4_000)
    // Both are the person's, with no reply between: they are costed apart.
    let kept = try AgentHarness.fitting(
      [.user(text: long), .user(text: "and now?")], instructions: "Be brief.", tokens: 4_096)
    #expect(kept == [.user(text: "and now?")])
  }

  @Test("a message too long by itself is refused in words")
  func tooLong() {
    let long = String(repeating: "word ", count: 4_000)
    #expect(throws: AgentHarnessError.self) {
      try AgentHarness.fitting([.user(text: long)], instructions: "Be brief.", tokens: 4_096)
    }
  }
}

import AI
import Foundation
#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif
import HarmonyCore
import Kten
import Testing
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

@testable import HarmonyClient

/// The computer's half of a model request sent through its tunnel.
@Suite("Model relay answer")
struct ModelRelayAnswerTests {
  @Test("only model providers are connected to, over TLS", arguments: [
    ("https://api.anthropic.com/v1/messages", true),
    ("https://platform.claude.com/v1/oauth/token", true),
    ("https://chatgpt.com/backend-api/codex/responses", true),
    ("https://server.codeium.com/anything", true),
    ("http://api.anthropic.com/v1/messages", false),
    ("https://api.anthropic.com:8443/v1/messages", false),
    ("https://api.anthropic.com.example.net/v1/messages", false),
    ("https://user:pass@api.anthropic.com/v1/messages", false),
    ("https://192.168.1.1/admin", false),
    ("https://localhost/", false),
  ])
  func addresses(address: String, allowed: Bool) throws {
    let url = try #require(URL(string: address))
    if allowed {
      try ModelRelayAnswer.check(url)
    } else {
      #expect(throws: ModelRelayAnswer.Failure.self) { try ModelRelayAnswer.check(url) }
    }
  }

  @Test("a refused address reaches no transport, and the server is told why")
  func refusal() async throws {
    let provider = ScriptedProvider()
    let wire = Wire([
      .metadata(try KtenEncoder().encode(
        ModelRelayRequestHead(url: "https://example.net/", method: "GET", headers: [:], timeout: 5))),
      .end,
    ])
    await #expect(throws: ModelRelayAnswer.Failure.refusedAddress("example.net")) {
      try await ModelRelayAnswer.answer(
        read: { await wire.read() }, write: { await wire.write($0) }, through: provider)
    }
    #expect(await provider.requests.isEmpty)
    guard case .failure(let reason)? = await wire.written.last else {
      Issue.record("the server was not told")
      return
    }
    #expect(String(decoding: reason, as: UTF8.self).contains("example.net"))
  }

  private static func wire(_ url: String, method: String = "POST") throws -> Wire {
    Wire([
      .metadata(try KtenEncoder().encode(ModelRelayRequestHead(
        url: url, method: method,
        headers: ["Authorization": "Bearer k", "Content-Type": "application/json", "Cookie": "a=b"], timeout: 5))),
      .end,
    ])
  }

  private static func endpoints(_ transport: ScriptedProvider) throws -> ModelRelayAnswer.Endpoints {
    let address = try EndpointAddress("http://127.0.0.1:1976/v1")
    return ModelRelayAnswer.Endpoints(
      permits: { url, method in address.permits(url, method: method) }, transport: transport)
  }

  @Test("an endpoint of this computer is reached over http, with only the headers it needs")
  func endpoint() async throws {
    let provider = ScriptedProvider()
    let endpoint = ScriptedProvider()
    let wire = try Self.wire("http://127.0.0.1:1976/v1/chat/completions")
    try await ModelRelayAnswer.answer(
      read: { await wire.read() }, write: { await wire.write($0) }, through: provider,
      endpoints: try Self.endpoints(endpoint))
    let sent = try #require(await endpoint.requests.first)
    #expect(sent.value(forHTTPHeaderField: "Authorization") == "Bearer k")
    #expect(sent.value(forHTTPHeaderField: "Cookie") == nil)
    #expect(await provider.requests.isEmpty)
  }

  @Test("an address that is no endpoint of this computer reaches nothing", arguments: [
    "http://127.0.0.1:1977/v1/chat/completions",
    "http://192.168.1.1:1976/v1/chat/completions",
    "http://127.0.0.1:1976/v1/%2e%2e/admin",
    "http://169.254.169.254/latest/meta-data",
    "http://api.anthropic.com/v1/messages",
  ])
  func notAnEndpoint(url: String) async throws {
    let provider = ScriptedProvider()
    let endpoint = ScriptedProvider()
    let wire = try Self.wire(url)
    await #expect(throws: ModelRelayAnswer.Failure.self) {
      try await ModelRelayAnswer.answer(
        read: { await wire.read() }, write: { await wire.write($0) }, through: provider,
        endpoints: try Self.endpoints(endpoint))
    }
    #expect(await endpoint.requests.isEmpty)
    #expect(await provider.requests.isEmpty)
  }

  @Test("an endpoint's redirect is refused, not followed or passed on")
  func redirect() async throws {
    let endpoint = ScriptedProvider(status: 302)
    let wire = try Self.wire("http://127.0.0.1:1976/v1/models", method: "GET")
    await #expect(throws: ModelRelayAnswer.Failure.redirected("http://127.0.0.1:1976")) {
      try await ModelRelayAnswer.answer(
        read: { await wire.read() }, write: { await wire.write($0) }, through: ScriptedProvider(),
        endpoints: try Self.endpoints(endpoint))
    }
    #expect(await wire.written.contains { if case .metadata = $0 { true } else { false } } == false)
  }

  @Test("a request that ends early is not sent")
  func truncated() async throws {
    let provider = ScriptedProvider()
    let wire = Wire([
      .metadata(try KtenEncoder().encode(
        ModelRelayRequestHead(url: "https://api.openai.com/v1/responses", method: "POST", headers: [:], timeout: 5))),
      .body(Data("half".utf8)),
    ])
    await #expect(throws: ModelRelayFrameError.truncated) {
      try await ModelRelayAnswer.answer(
        read: { await wire.read() }, write: { await wire.write($0) }, through: provider)
    }
    #expect(await provider.requests.isEmpty)
  }
}

private actor ScriptedProvider: HTTPTransport {
  private(set) var requests: [URLRequest] = []
  private let status: Int

  init(status: Int = 200) { self.status = status }

  func open(_ request: URLRequest) async throws -> HTTPResponse {
    requests.append(request)
    return HTTPResponse(head: HTTPResponseHead(status: status, headers: [:]), body: AsyncThrowingStream { $0.finish() })
  }
}

private actor Wire {
  private var incoming: [ModelRelayFrame]
  private(set) var written: [ModelRelayFrame] = []

  init(_ incoming: [ModelRelayFrame]) { self.incoming = incoming }

  func read() -> ModelRelayFrame? { incoming.isEmpty ? nil : incoming.removeFirst() }
  func write(_ frame: ModelRelayFrame) { written.append(frame) }
}

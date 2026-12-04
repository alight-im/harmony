import AI
import Foundation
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

  func open(_ request: URLRequest) async throws -> HTTPResponse {
    requests.append(request)
    return HTTPResponse(head: HTTPResponseHead(status: 200, headers: [:]), body: AsyncThrowingStream { $0.finish() })
  }
}

private actor Wire {
  private var incoming: [ModelRelayFrame]
  private(set) var written: [ModelRelayFrame] = []

  init(_ incoming: [ModelRelayFrame]) { self.incoming = incoming }

  func read() -> ModelRelayFrame? { incoming.isEmpty ? nil : incoming.removeFirst() }
  func write(_ frame: ModelRelayFrame) { written.append(frame) }
}

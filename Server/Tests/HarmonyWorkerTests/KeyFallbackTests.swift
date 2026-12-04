import AI
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing

@testable import HarmonyWorker

/// A key Harmony sends out moves to the next key only when the provider
/// refuses it as invalid.
@Suite("Key fallback")
struct KeyFallbackTests {
  /// A provider that answers each key with a fixed status (200 by default)
  /// and keeps the keys it was sent.
  actor Provider: HTTPTransport {
    let statuses: [String: Int]
    private(set) var sent: [String] = []

    init(_ statuses: [String: Int]) {
      self.statuses = statuses
    }

    func open(_ request: URLRequest) async throws -> HTTPResponse {
      let key = request.value(forHTTPHeaderField: "x-api-key") ?? ""
      sent.append(key)
      let data = Data("answer".utf8)
      return HTTPResponse(
        head: HTTPResponseHead(status: statuses[key] ?? 200),
        body: AsyncThrowingStream { $0.yield(data); $0.finish() })
    }
  }

  func fallback(_ keys: [String]) -> KeyFallback {
    KeyFallback(secret: .parallel, keys: ServerKeys([ServerSecret.parallel.variable: SecretKeys(keys)]))
  }

  func send(_ fallback: KeyFallback, to provider: Provider) async throws -> Int {
    try await fallback.open(via: provider) { key in
      var request = URLRequest(url: URL(string: "https://provider.example/v1/search")!)
      request.setValue(key, forHTTPHeaderField: "x-api-key")
      return request
    }.head.status
  }

  @Test func aRefusedKeyMovesToTheNext() async throws {
    let provider = Provider(["key-revoked": 401, "key-forbidden": 403])
    let status = try await send(fallback(["key-revoked", "key-forbidden", "key-good"]), to: provider)
    #expect(status == 200)
    #expect(await provider.sent == ["key-revoked", "key-forbidden", "key-good"])
  }

  @Test func theNewestKeyIsTheOnlyOneSentWhileItWorks() async throws {
    let provider = Provider([:])
    _ = try await send(fallback(["key-new", "key-old"]), to: provider)
    #expect(await provider.sent == ["key-new"])
  }

  @Test func aRateLimitIsNotRetriedWithAnotherKey() async throws {
    let provider = Provider(["key-new": 429])
    let status = try await send(fallback(["key-new", "key-old"]), to: provider)
    #expect(status == 429)
    #expect(await provider.sent == ["key-new"])
  }

  @Test func theLastRefusalIsReturned() async throws {
    let provider = Provider(["key-a": 401, "key-b": 401])
    #expect(try await send(fallback(["key-a", "key-b"]), to: provider) == 401)
  }

  @Test func noKeyIsAnError() async throws {
    await #expect(throws: ServerSecretsError.noKeys(name: "harmony-parallel-api-key")) {
      try await send(fallback([]), to: Provider([:]))
    }
  }

  @Test func theWebToolsFallBackToo() async throws {
    let provider = Provider(["key-revoked": 401])
    let tools = WebTools(
      keys: ServerKeys([ServerSecret.parallel.variable: SecretKeys(["key-revoked", "key-good"])]),
      transport: provider)
    _ = try await tools.search(WebSearchInput(objective: "swift", searchQueries: nil, mode: nil), model: "m")
    #expect(await provider.sent == ["key-revoked", "key-good"])
  }
}

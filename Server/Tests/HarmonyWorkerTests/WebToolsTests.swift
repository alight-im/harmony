import AI
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing

@testable import HarmonyWorker

/// Replies search and read the web through Parallel (docs/DATA.md, Web tools).
@Suite("Web tools")
struct WebToolsTests {
  /// Answers every request with `body` and keeps the last request.
  actor FakeParallel: HTTPTransport {
    let status: Int
    let body: String
    private(set) var request: URLRequest?

    init(status: Int = 200, body: String) {
      self.status = status
      self.body = body
    }

    func open(_ request: URLRequest) async throws -> HTTPResponse {
      self.request = request
      let data = Data(body.utf8)
      return HTTPResponse(
        head: HTTPResponseHead(status: status),
        body: AsyncThrowingStream { $0.yield(data); $0.finish() })
    }
  }

  @Test func aSearchSendsTheQueriesAndNumbersTheSources() async throws {
    let parallel = FakeParallel(body: """
      {"results":[{"url":"https://a.example","title":"A","publish_date":"2026-11-01","excerpts":["one","two"]}]}
      """)
    let tools = WebTools(key: "key", transport: parallel)
    let text = try await tools.search(
      WebSearchInput(objective: "Find A", searchQueries: ["a b c", "d e f", "g h i"], mode: nil), model: "gpt")
    #expect(text == "[1] A\nhttps://a.example (2026-11-01)\none\ntwo\n\n")
    let request = try #require(await parallel.request)
    #expect(request.url?.absoluteString == "https://api.parallel.ai/v1/search")
    #expect(request.value(forHTTPHeaderField: "x-api-key") == "key")
    let sent = try #require(request.httpBody.map { String(decoding: $0, as: UTF8.self) })
    #expect(sent.contains("\"search_queries\":[\"a b c\",\"d e f\",\"g h i\"]"))
    #expect(sent.contains("\"mode\":\"basic\""))
  }

  @Test func readingPagesWithoutAnObjectiveGivesThemWhole() async throws {
    let parallel = FakeParallel(body: """
      {"results":[{"url":"https://a.example","title":"A","full_content":"# Page"}],"errors":[{"url":"https://b.example"}]}
      """)
    let tools = WebTools(key: "key", transport: parallel)
    let text = try await tools.fetch(
      WebFetchInput(urls: ["https://a.example", "https://b.example"], objective: nil, fullContent: nil), model: "gpt")
    #expect(text == "[1] A\nhttps://a.example\n# Page\n\nCould not read https://b.example\n")
    let sent = try #require(await parallel.request?.httpBody.map { String(decoding: $0, as: UTF8.self) })
    #expect(sent.contains("\"full_content\":true"))
  }

  @Test func aFailedRequestTellsTheModelWhy() async throws {
    let tools = WebTools(key: "key", transport: FakeParallel(status: 401, body: "bad key"))
    let text = try await tools.search(WebSearchInput(objective: "x", searchQueries: nil, mode: nil), model: "gpt")
    #expect(text == "The web request failed (401): bad key")
  }
}

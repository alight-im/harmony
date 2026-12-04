import AI
import Foundation
import HarmonyCore

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

/// The tools that read the web, `web_search` and `web_fetch`, backed by
/// Parallel (docs/DATA.md, Worker). The model gets numbered sources it cites
/// as Markdown links.
public struct WebTools: Sendable {
  static let base = URL(string: "https://api.parallel.ai/v1")!
  /// How much text a search gives the model, across its sources.
  static let searchCharacters = 25_000
  /// How much text reading pages gives the model, across them.
  static let fetchCharacters = 40_000

  private let keys: KeyFallback
  private let transport: any HTTPTransport

  /// Tools that use Parallel's API with the keys of ACS secret
  /// `harmony-parallel-api-key` (`PARALLEL_API_KEY`), as `keys` holds them at
  /// each request: the newest first, the next when Parallel refuses it.
  public init(keys: ServerKeys, transport: any HTTPTransport = URLSessionTransport()) {
    self.keys = KeyFallback(secret: .parallel, keys: keys)
    self.transport = transport
  }

  /// Tools that use Parallel's API with the one key `key`.
  public init(key: String, transport: any HTTPTransport = URLSessionTransport()) {
    self.init(keys: ServerKeys([ServerSecret.parallel.variable: SecretKeys([key])]), transport: transport)
  }

  /// The tools a reply on `model` gets; Parallel is told which model reads
  /// the results.
  func tools(model: String) -> [any AnyAgentTool] {
    [
      AgentTool<WebSearchInput, String>(name: "web_search", purposeField: "objective", hiddenFields: ["mode"]) { input in
        try await search(input, model: model)
      },
      AgentTool<WebFetchInput, String>(name: "web_fetch") { input in
        try await fetch(input, model: model)
      },
    ]
  }

  func search(_ input: WebSearchInput, model: String) async throws -> String {
    let objective = input.objective?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    var queries = (input.searchQueries ?? []).filter { !$0.isEmpty }
    if queries.isEmpty, objective.isEmpty { return "Give an objective and search_queries." }
    if queries.isEmpty { queries = [objective] }
    let request = ParallelRequest(
      objective: objective.isEmpty ? nil : objective, searchQueries: queries,
      mode: input.mode == "advanced" ? "advanced" : "basic",
      maxCharsTotal: Self.searchCharacters, clientModel: model)
    return try await call("search", request, full: false)
  }

  func fetch(_ input: WebFetchInput, model: String) async throws -> String {
    let urls = input.urls.filter { !$0.isEmpty }
    guard !urls.isEmpty else { return "Give at least one URL." }
    let objective = input.objective?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    let full = objective.isEmpty || input.fullContent == true
    let request = ParallelRequest(
      objective: objective.isEmpty ? nil : objective, urls: Array(urls.prefix(10)),
      maxCharsTotal: Self.fetchCharacters, clientModel: model,
      advancedSettings: ParallelRequest.Settings(fullContent: full))
    return try await call("extract", request, full: full)
  }

  /// Posts `body` to Parallel. A failed request comes back to the model as
  /// text it can act on rather than ending the reply.
  private func call(_ path: String, _ body: ParallelRequest, full: Bool) async throws -> String {
    var request = URLRequest(url: Self.base.appending(path: path))
    request.httpMethod = "POST"
    request.timeoutInterval = 60
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.httpBody = try JSONEncoder().encode(body)
    let response: HTTPResponse
    do {
      response = try await keys.open(via: transport) { key in
        var signed = request
        signed.setValue(key, forHTTPHeaderField: "x-api-key")
        return signed
      }
    } catch {
      return "The web request failed: \(error.localizedDescription)"
    }
    var data = Data()
    for try await chunk in response.body { data += chunk }
    guard response.head.status == 200 else {
      let detail = String(decoding: data.prefix(500), as: UTF8.self)
      return "The web request failed (\(response.head.status)): \(detail)"
    }
    do {
      return try JSONDecoder().decode(ParallelResults.self, from: data).text(full: full)
    } catch {
      return "The web request returned something unreadable: \(error)"
    }
  }
}

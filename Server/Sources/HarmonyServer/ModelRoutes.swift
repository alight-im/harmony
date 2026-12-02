import AI
import AISubscriptions
import AISubscriptionsInternal
import Foundation
import HarmonyCore
import HarmonyWorker
import Hummingbird
import HTTPTypes
import KwiftDB
import Logging
import ModelBoard
import NIOCore
import NIOFoundationCompat

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

/// The model providers the account's logins reach, as ordinary HTTP
/// endpoints (docs/DATA.md, Model endpoints).
///
/// `POST /v1/messages` (and `/v1/messages/count_tokens`) is Anthropic's
/// Messages API, `POST /v1/responses` is OpenAI's Responses API and
/// `GET /v1/models` lists the model ids the caller's logins serve. A client
/// such as Claude Code points at the server's HTTP address with a sign-in
/// token as its key; each request goes out through ``ModelLoginTransport``,
/// so login choice, token refresh and usage accounting work exactly as they
/// do for replies.
struct ModelRoutes: Sendable {
  /// Where Messages API requests go.
  static let anthropicRoot = "https://api.anthropic.com"
  /// Where Responses API requests go (docs/DATA.md, Model logins).
  static let openAIRoot = "https://api.openai.com/v1"
  /// The largest request body a model endpoint accepts.
  static let maximumSize = 64 * 1024 * 1024
  /// How long a request may run, matching the gateway's own deadline.
  static let timeout: TimeInterval = 3600

  let signIn: SignIn
  let transport: ModelLoginTransport
  let logins: ModelLoginRows
  /// Records each forwarded request's usage (docs/USAGE.md).
  let usage: ModelUsageLedger?

  private static let usageLogger = Logger(label: "harmony.usage")

  /// Request headers that never reach the provider: hop-by-hop fields, the
  /// client's own credentials and encodings the transport does not decode.
  private static let skippedHeaders: Set<String> = [
    "authorization", "x-api-key", "host", "content-length", "connection",
    "transfer-encoding", "accept-encoding", "cookie",
  ]

  func add<Context: RequestContext>(to router: Hummingbird.Router<Context>) {
    router.post("v1/messages") { request, _ in
      try await self.messages(request, path: "/v1/messages")
    }
    router.post("v1/messages/count_tokens") { request, _ in
      try await self.messages(request, path: "/v1/messages/count_tokens")
    }
    router.post("v1/responses") { request, _ in
      try await self.responses(request)
    }
    router.get("v1/models") { request, _ in
      try await self.models(request)
    }
  }

  // MARK: Messages

  /// Forwards a Messages API request to Anthropic signed with one of the
  /// caller's Claude logins, and streams the raw response back.
  private func messages(_ request: Request, path: String) async throws -> Response {
    let owner = try await owner(request)
    let body = try await claudeBody(of: request)
    var upstream = URLRequest(url: try Self.url(Self.anthropicRoot + path))
    upstream.httpMethod = "POST"
    upstream.httpBody = body
    upstream.timeoutInterval = Self.timeout
    copyHeaders(of: request, to: &upstream)
    var betas = (upstream.value(forHTTPHeaderField: "anthropic-beta") ?? "")
      .split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
    if !betas.contains(ClaudeSubscription.beta) { betas.append(ClaudeSubscription.beta) }
    upstream.setValue(betas.joined(separator: ","), forHTTPHeaderField: "anthropic-beta")
    if upstream.value(forHTTPHeaderField: "anthropic-version") == nil {
      upstream.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
    }
    upstream.setValue("application/json", forHTTPHeaderField: "Content-Type")
    // Counting tokens uses no model.
    return try await open(upstream, for: owner, recording: path == "/v1/messages" ? .anthropic : nil)
  }

  /// The request body with Claude Code's identity block first in `system`,
  /// which Anthropic requires of OAuth tokens.
  private func claudeBody(of request: Request) async throws -> Data {
    var request = request
    let data = Data(buffer: try await request.collectBody(upTo: Self.maximumSize))
    guard var document = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
      throw HTTPError(.badRequest, message: "The request body is not a JSON object.")
    }
    let identity: [String: Any] = ["type": "text", "text": ClaudeSubscription.identity]
    switch document["system"] {
    case let blocks as [[String: Any]]:
      let first = blocks.first?["text"] as? String
      if first?.hasPrefix(ClaudeSubscription.identity) != true {
        document["system"] = [identity] + blocks
      }
    case let text as String where !text.isEmpty:
      if !text.hasPrefix(ClaudeSubscription.identity) {
        document["system"] = [identity, ["type": "text", "text": text]]
      }
    default:
      document["system"] = [identity]
    }
    do { return try JSONSerialization.data(withJSONObject: document) } catch {
      throw HTTPError(.badRequest, message: "The request body could not be rewritten: \(error)")
    }
  }

  // MARK: Responses

  /// Forwards a Responses API request to OpenAI signed with one of the
  /// caller's OpenAI logins, and streams the raw response back. `store` is
  /// always false: subscription logins cannot store.
  private func responses(_ request: Request) async throws -> Response {
    let owner = try await owner(request)
    var request = request
    let data = Data(buffer: try await request.collectBody(upTo: Self.maximumSize))
    guard var document = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
      throw HTTPError(.badRequest, message: "The request body is not a JSON object.")
    }
    document["store"] = false
    let body: Data
    do { body = try JSONSerialization.data(withJSONObject: document) } catch {
      throw HTTPError(.badRequest, message: "The request body could not be rewritten: \(error)")
    }
    var upstream = URLRequest(url: try Self.url(Self.openAIRoot + "/responses"))
    upstream.httpMethod = "POST"
    upstream.httpBody = body
    upstream.timeoutInterval = Self.timeout
    copyHeaders(of: request, to: &upstream)
    // The sentinel ``ModelLoginTransport/openAIKey`` marks the request for a
    // login of the account; the transport swaps it for the login's token.
    upstream.setValue("Bearer \(ModelLoginTransport.openAIKey)", forHTTPHeaderField: "Authorization")
    upstream.setValue("application/json", forHTTPHeaderField: "Content-Type")
    return try await open(upstream, for: owner, recording: .openAI)
  }


  // MARK: Models

  /// The model ids the caller's logins serve, in the shared shape the
  /// Messages and Responses APIs both answer (`id` plus each API's fields).
  private func models(_ request: Request) async throws -> Response {
    let owner = try await owner(request)
    var ids: [String: String] = [:]
    for login in try await logins.allLogins() where login.owner == owner {
      for id in login.served ?? [] { ids[id] = ids[id] ?? login.provider.rawValue }
    }
    let listed = ids.sorted { $0.key < $1.key }
    let data = listed.map { id, provider in
      [
        "id": id,
        "object": "model",
        "created": 0,
        "owned_by": provider,
        "type": "model",
        "display_name": id,
      ] as [String: Any]
    }
    let document: [String: Any] = [
      "object": "list",
      "data": data,
      "has_more": false,
      "first_id": listed.first?.key ?? "",
      "last_id": listed.last?.key ?? "",
    ]
    let body = try JSONSerialization.data(withJSONObject: document)
    return Response(
      status: .ok,
      headers: [.contentType: "application/json"],
      body: ResponseBody(byteBuffer: ByteBuffer(data: body))
    )
  }

  // MARK: Shared

  /// Sends `upstream` through the model-login machinery as `owner` and
  /// streams the provider's response back unchanged. With `service`, the
  /// request's usage, read from the response as it passes, is recorded
  /// (docs/USAGE.md).
  private func open(_ upstream: URLRequest, for owner: String, recording service: Service?) async throws -> Response {
    let receipt = ModelCallReceipt()
    let started = Date()
    let sent = ContinuousClock.now
    // The body is the JSON object `messages`/`responses` just wrote.
    let model = try upstream.httpBody
      .flatMap { try JSONSerialization.jsonObject(with: $0) as? [String: Any] }
      .flatMap { $0["model"] as? String } ?? "unknown"
    let record: @Sendable (AI.Usage?, String?) async -> Void = { [usage] used, failure in
      guard let usage, let service else { return }
      await usage.recordProxied(
        owner: owner, provider: service, model: model, usage: used, started: started, duration: .now - sent,
        served: await receipt.served, failure: failure)
    }
    let upstreamResponse: AI.HTTPResponse
    do {
      upstreamResponse = try await ModelCallReceipt.$current.withValue(receipt) {
        try await ModelLoginScope.$current.withValue(ModelLoginScope(owner: owner)) {
          try await transport.open(upstream)
        }
      }
    } catch {
      await record(nil, "\(error)")
      throw Self.failure(error)
    }
    let status = upstreamResponse.head.status
    let eventStream = upstreamResponse.head.value(for: "content-type")?.contains("text/event-stream") ?? false
    var headers = HTTPFields()
    for (name, value) in upstreamResponse.head.headers {
      let lower = name.lowercased()
      // content-length and content-encoding no longer describe the body:
      // the client transport decompresses transparently and chunks arrive
      // as a stream.
      if Self.skippedHeaders.contains(lower) || lower == "content-length" || lower == "content-encoding" { continue }
      guard let field = HTTPField.Name(name) else { continue }
      headers.append(HTTPField(name: field, value: value))
    }
    return Response(
      status: HTTPResponse.Status(code: upstreamResponse.head.status),
      headers: headers,
      body: ResponseBody { writer in
        var scanner = ProxyUsageScanner(eventStream: eventStream)
        do {
          for try await chunk in upstreamResponse.body {
            scanner.consume(chunk)
            try await writer.write(ByteBuffer(data: chunk))
          }
          try await writer.finish(nil)
        } catch {
          await record(scanner.finish(), "\(error)")
          throw error
        }
        let used = scanner.finish()
        if used == nil, let unreadable = scanner.unreadable {
          Self.usageLogger.warning("proxied response usage unreadable", metadata: ["error": "\(unreadable)"])
        }
        await record(used, (200..<300).contains(status) ? nil : "HTTP \(status)")
      }
    )
  }

  /// The account the request's token signs in as, from `Authorization:
  /// Bearer` or `x-api-key`; 401 without a valid one.
  private func owner(_ request: Request) async throws -> String {
    var token: String?
    if let header = request.headers[.authorization], header.hasPrefix("Bearer ") {
      token = String(header.dropFirst(7))
    } else {
      token = Self.header("x-api-key", of: request)
    }
    guard let token else { throw HTTPError(.unauthorized) }
    let identity: Value
    do { identity = try await signIn.authenticate(.text(token)) } catch {
      throw HTTPError(.unauthorized, message: "\(error)")
    }
    guard case .text(let owner) = identity else { throw HTTPError(.unauthorized) }
    return owner
  }

  /// Every client header except ``skippedHeaders``, added to `upstream`.
  private func copyHeaders(of request: Request, to upstream: inout URLRequest) {
    for field in request.headers {
      let name = field.name.rawName
      if Self.skippedHeaders.contains(name.lowercased()) { continue }
      upstream.addValue(field.value, forHTTPHeaderField: name)
    }
  }

  /// The named header's value, matched without case.
  private static func header(_ name: String, of request: Request) -> String? {
    for field in request.headers where field.name.rawName.caseInsensitiveCompare(name) == .orderedSame {
      return field.value
    }
    return nil
  }

  private static func url(_ string: String) throws -> URL {
    guard let url = URL(string: string) else {
      throw HTTPError(.internalServerError, message: "The endpoint URL is not valid: \(string)")
    }
    return url
  }

  /// `error` as an ``HTTPError``, keeping the status a model-login failure
  /// carries (401, 404, 429); the message reaches the client unchanged.
  private static func failure(_ error: any Error) -> HTTPError {
    if let error = error as? HTTPError { return error }
    let status: Int
    let message: String
    switch error {
    case AIError.service(let failure):
      (status, message) = (failure.status, failure.message)
    case AIError.status(let code):
      (status, message) = (code, "The provider answered \(code).")
    default:
      (status, message) = (502, "\(error)")
    }
    return HTTPError(HTTPResponse.Status(code: status), message: message)
  }
}

import AI
import AISubscriptions
import AISubscriptionsInternal
import Foundation
import HarmonyCore
import HarmonyWorker
import Logging

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

/// Signs Claude, OpenAI, NVIDIA NIM, OpenRouter and Devin requests with a login of the account the request
/// is made for (``ModelLoginScope``), choosing the login by rotation or by
/// the conversation's affinity, and moving to the next login when one is out
/// of usage (docs/DATA.md, Model logins).
///
/// Claude requests are the ones ``ClaudeSubscriptionBackend`` sends: the
/// OAuth beta without a token. OpenAI and NVIDIA NIM requests carry a sentinel
/// as their API key. Every other request passes through untouched.
///
/// A request signed with a login never leaves from this server: it goes
/// through the tunnel of one of the account's computers (``ModelRelay``), as
/// does refreshing the login's token.
struct ModelLoginTransport: HTTPTransport {
  /// The API key the OpenAI backend is built with; replaced by a login's token.
  static let openAIKey = "harmony-model-login"
  /// The API key the NVIDIA NIM backend is built with; replaced by a login's key.
  static let nvidiaNIMKey = "harmony-nvidia-nim-login"
  /// The API key the OpenRouter backend is built with; replaced by a login's key.
  static let openRouterKey = "harmony-openrouter-login"

  private static let logger = Logger(label: "harmony.model-logins")

  /// Carries only requests made with no login of a person's.
  let base: any HTTPTransport
  let relay: ModelRelay
  let rows: ModelLoginRows
  let sessions: ModelLoginSessions
  /// Harmony's own OpenRouter key, which serves OpenRouter's free models to
  /// accounts with no OpenRouter login (docs/DATA.md, Accounts:
  /// Harmony-served models); nil when the server has none.
  var harmonyOpenRouterKey: String? = nil
  /// Whether this server makes Cloud computers. When it does not, no request
  /// goes through Cloud.
  var offersCloud = false
  var now: @Sendable () -> Date = Date.init

  func open(_ request: URLRequest) async throws -> HTTPResponse {
    guard let provider = Self.provider(of: request) else { return try await base.open(request) }
    guard let scope = ModelLoginScope.current else {
      throw Self.failure(401, "A model request was made for no account.")
    }
    // Devin's surface is unofficial: only Alight internal developers, checked
    // on every request (docs/DATA.md, Model logins).
    if provider.requiresInternalDeveloper,
      try await rows.programs(of: scope.owner)?.isInternalDeveloper != true
    {
      throw Self.failure(403, "\(provider.title) is available only to Alight internal developers.")
    }
    let linked = try await rows.logins(of: scope.owner, with: provider)
    // A login is held by one computer and used only there: a conversation's
    // requests use the logins of the computer that sends them, its own or,
    // for a conversation on Cloud that Cloud cannot serve, the machine that
    // holds one (docs/DATA.md, Model logins). A pinned login (listing what
    // it serves) is asked alone, through its holder.
    let computer: ModelLoginComputer?
    if scope.login != nil {
      computer = nil
    } else {
      switch try await rows.route(
        for: scope, provider: provider, logins: linked, offersCloud: offersCloud, now: milliseconds())
      {
      case .through(let through): computer = through
      case .holdersOffline(let names):
        Self.logger.notice(
          "no computer holding a login is online",
          metadata: ["provider": "\(provider.rawValue)", "conversation": "\(scope.conversation ?? "")"])
        throw Self.failure(424, ModelLoginSender.holdersOffline(provider, names: names))
      case .noHolder(let cloud):
        if let served = try await harmonyServed(request, provider: provider) { return served }
        guard !linked.isEmpty else { throw Self.failure(401, "Link a \(provider.title) login in Settings first.") }
        throw Self.failure(401, ModelLoginSender.noHolder(provider, cloudOffered: cloud))
      }
    }
    let all = ModelLoginHolding.eligible(linked, on: computer)
    guard !all.isEmpty else {
      if let served = try await harmonyServed(request, provider: provider) { return served }
      if let computer, !linked.isEmpty {
        throw Self.failure(401, ModelLoginHolding.noLogin(provider, on: computer))
      }
      throw Self.failure(401, "Link a \(provider.title) login in Settings first.")
    }
    let candidates: [ModelLoginRecord]
    if let pinned = scope.login {
      guard let login = all.first(where: { $0.login == pinned }) else {
        throw Self.failure(404, "The \(provider.title) login \(pinned) no longer exists.")
      }
      candidates = [login]
    } else {
      // Never a login that does not serve the model the request names
      // (docs/DATA.md, Model logins, served models).
      let logins: [ModelLoginRecord]
      let model = try Self.model(of: request)
      if let model {
        logins = all.filter { ServedModels.serves($0, id: model) }
        guard !logins.isEmpty else {
          throw Self.failure(404, "None of your \(provider.title) logins serves \(model).")
        }
      } else {
        logins = all
      }
      candidates = try await choose(from: logins, provider: provider, scope: scope, model: model)
    }
    for (index, login) in candidates.enumerated() {
      let session = await sessions.session(for: login)
      let tunnel = relay.transport(owner: scope.owner, device: computer?.deviceID ?? login.holder)
      var response: HTTPResponse
      do {
        response = try await send(request, provider: provider, session: session, through: tunnel)
      } catch AIError.service(let failure) where failure.kind == ModelRelay.unreachable && index + 1 < candidates.count {
        // Another login may be held by a computer that is online.
        Self.logger.notice(
          "login's computer not reached; trying the next login",
          metadata: ["login": "\(login.login)", "error": "\(failure.message)"])
        continue
      }
      let windows = Self.windows(in: response.head, provider: provider, now: now())
      let limited: Bool
      (response, limited) = try await Self.checkLimit(response, provider: provider)
      // The usage row of the request names the login that answered and the
      // windows it answered with (docs/USAGE.md).
      await ModelCallReceipt.current?.note(login: login.login, windows: windows, httpStatus: response.head.status)
      if limited {
        await note(usage: windows, limitedOn: login, owner: scope.owner)
        if index + 1 < candidates.count { continue }
        return response
      }
      if let windows, windows != login.windows {
        await note(usage: windows, limitedOn: nil, of: login, owner: scope.owner)
      }
      if (200..<300).contains(response.head.status) {
        await recordConversation(scope, provider: provider, login: login.login)
        await take(login, on: computer)
        if provider == .openai {
          let watched = response.body
          response.body = UsageLimitScanner.watching(watched) { [self] in
            await note(usage: nil, limitedOn: login, owner: scope.owner)
          }
        }
      }
      return response
    }
    throw Self.failure(429, "Every \(provider.title) login is out of usage.")
  }

  /// Harmony serves free OpenRouter models from the server itself, with its
  /// own key and no login (docs/DATA.md, Accounts: Harmony-served models);
  /// nil for any other request.
  private func harmonyServed(_ request: URLRequest, provider: ModelLoginProvider) async throws -> HTTPResponse? {
    guard provider == .openRouter, let key = harmonyOpenRouterKey, let model = try Self.model(of: request),
      HarmonyServedModels.serves(model)
    else { return nil }
    return try await base.open(Self.signed(request, with: key))
  }

  // MARK: Choosing

  /// The logins to try in order: the conversation's own when it keeps to
  /// one, else logins with usage left first, then the rest, by `order`.
  ///
  /// Remembered usage only orders the logins; it never refuses a request.
  /// A login that looks out of usage is still tried, and when the provider
  /// is in fact out, its own answer reaches the person.
  private func choose(
    from logins: [ModelLoginRecord], provider: ModelLoginProvider, scope: ModelLoginScope,
    model: String?
  )
    async throws -> [ModelLoginRecord]
  {
    let keeps =
      try await rows.preferences(of: scope.owner)?.keepsConversations(on: provider)
      ?? provider.keepsConversationsByDefault
    if keeps, let conversation = scope.conversation,
      let recorded = try await rows.conversation(conversation, of: scope.owner)?.login(
        for: provider),
      let login = logins.first(where: { $0.login == recorded })
    {
      return [login]
    }
    let at = milliseconds()
    let out = logins.filter { $0.isOutOfUsage(at: at, model: model) }
    return logins.filter { !out.contains($0) } + out
  }

  // MARK: Sending

  /// Sends `request` through `tunnel`, signed with the session's token, once
  /// more with a fresh token when the provider answers 401.
  private func send(
    _ request: URLRequest, provider: ModelLoginProvider, session: ModelLoginSession, through tunnel: any HTTPTransport
  ) async throws -> HTTPResponse {
    let token = try await session.accessToken(through: tunnel)
    let response = try await tunnel.open(try Self.signed(request, with: token, provider: provider))
    // Keys do not refresh; a Devin login refreshes when it can mint.
    guard response.head.status == 401, !provider.usesAPIKey || provider == .devin else { return response }
    let fresh = try await session.refresh(replacing: token, through: tunnel)
    return try await tunnel.open(try Self.signed(request, with: fresh.access, provider: provider))
  }

  /// Whether `response` says the login is out of usage, and the response to
  /// hand on (its body read and replayed when it had to be inspected).
  private static func checkLimit(_ response: HTTPResponse, provider: ModelLoginProvider)
    async throws
    -> (HTTPResponse, Bool)
  {
    switch provider {
    case .claude:
      return (response, response.head.status == 429)
    case .openai:
      guard !(200..<300).contains(response.head.status) else { return (response, false) }
      var body = Data()
      for try await chunk in response.body { body.append(chunk) }
      let text = String(decoding: body, as: UTF8.self)
      let limited =
        response.head.status == 429 || OpenAISignIn.usageLimitCodes.contains(where: text.contains)
      let replay = AsyncThrowingStream<Data, any Error> { continuation in
        continuation.yield(body)
        continuation.finish()
      }
      return (HTTPResponse(head: response.head, body: replay), limited)
    case .nvidiaNIM, .openRouter, .devin:
      return (response, response.head.status == 429)
    }
  }

  // MARK: Recording

  /// Saves what a response said about a login's usage: its windows, and,
  /// for providers with login-wide limits, that it is out of usage until its fullest
  /// window resets (or an hour when that is unknown).
  private func note(
    usage windows: [LoginUsageWindow]?, limitedOn login: ModelLoginRecord, owner: String
  ) async {
    await note(usage: windows, limitedOn: login, of: login, owner: owner)
  }

  private func note(
    usage windows: [LoginUsageWindow]?, limitedOn limitedLogin: ModelLoginRecord?,
    of login: ModelLoginRecord,
    owner: String
  ) async {
    let at = milliseconds()
    var limited: Int64?
    // A Claude 429 alone does not establish a shared limit or a reset time.
    // Keep the provider's actual windows and surface the rejection to the caller.
    if login.provider == .claude && windows == nil { return }
    if limitedLogin != nil && login.provider != .claude {
      let fullest = (windows ?? login.windows ?? []).max { $0.used < $1.used }
      limited = fullest?.resets.flatMap { $0 > at ? $0 : nil } ?? at + 60 * 60 * 1000
    }
    do {
      try await rows.record(
        ModelLoginUsage(
          owner: owner, login: login.login, windows: windows, limited: limited, at: at))
    } catch {
      Self.logger.error(
        "login usage not saved", metadata: ["login": "\(login.login)", "error": "\(error)"])
    }
  }

  /// Saves `login` as held by `computer` when it had no holder and served a
  /// computer other than Cloud (``ModelLoginHolding/taken(_:by:)``).
  private func take(_ login: ModelLoginRecord, on computer: ModelLoginComputer?) async {
    guard let taken = ModelLoginHolding.taken(login, by: computer) else { return }
    do {
      try await rows.save(taken)
    } catch {
      Self.logger.error(
        "login holder not saved", metadata: ["login": "\(login.login)", "error": "\(error)"])
    }
  }

  private func recordConversation(
    _ scope: ModelLoginScope, provider: ModelLoginProvider, login: String
  ) async {
    guard let conversation = scope.conversation else { return }
    do {
      guard
        try await rows.conversation(conversation, of: scope.owner)?.login(for: provider) != login
      else { return }
      try await rows.record(
        ConversationLoginRecord(
          owner: scope.owner, conversation: conversation,
          login: ConversationLogin(provider: provider, login: login)))
    } catch {
      Self.logger.error(
        "conversation login not saved",
        metadata: ["conversation": "\(conversation)", "error": "\(error)"])
    }
  }

  // MARK: Helpers

  /// The provider whose login signs `request`, or nil for any other request.
  /// The model a request's JSON body names, or nil for a request without a
  /// body, such as a model list.
  ///
  /// - Throws: When the body is not the JSON object a model request sends.
  static func model(of request: URLRequest) throws -> String? {
    // Devin's requests are protobuf; their model is not read here.
    if DevinRequestSigning.isPlaceholder(request) { return nil }
    guard let body = request.httpBody, !body.isEmpty else { return nil }
    struct Named: Decodable { let model: String? }
    do {
      return try JSONDecoder().decode(Named.self, from: body).model
    } catch {
      throw failure(400, "The \(request.url?.path ?? "model") request body is not readable JSON: \(error)")
    }
  }

  static func provider(of request: URLRequest) -> ModelLoginProvider? {
    let authorization = request.value(forHTTPHeaderField: "Authorization")
    if authorization == "Bearer \(openAIKey)" { return .openai }
    if authorization == "Bearer \(nvidiaNIMKey)" { return .nvidiaNIM }
    if authorization == "Bearer \(openRouterKey)" { return .openRouter }
    if DevinRequestSigning.isPlaceholder(request) { return .devin }
    if authorization == nil,
      request.value(forHTTPHeaderField: "anthropic-beta")?.contains(ClaudeSubscription.beta) == true
    {
      return .claude
    }
    return nil
  }

  /// `request` with a login's token: in Devin's `Basic` header and request
  /// metadata, a Bearer token for everyone else.
  private static func signed(_ request: URLRequest, with token: String, provider: ModelLoginProvider) throws
    -> URLRequest
  {
    if provider == .devin { return try DevinRequestSigning.signing(request, with: token) }
    return signed(request, with: token)
  }

  private static func signed(_ request: URLRequest, with token: String) -> URLRequest {
    var signed = request
    signed.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
    return signed
  }

  private static func windows(in head: HTTPResponseHead, provider: ModelLoginProvider, now: Date)
    -> [LoginUsageWindow]?
  {
    let quota =
      switch provider {
      case .claude: SubscriptionQuota.claude(head)
      case .openai: SubscriptionQuota.codex(head, now: now)
      case .nvidiaNIM, .openRouter, .devin: nil as SubscriptionQuota?
      }
    return quota.map { $0.windows.map(LoginUsageWindow.init) }
  }

  private static func failure(_ status: Int, _ message: String) -> AIError {
    AIError.service(ServiceFailure(status: status, kind: "model_login", message: message))
  }

  private func milliseconds() -> Int64 { Int64(now().timeIntervalSince1970 * 1000) }
}

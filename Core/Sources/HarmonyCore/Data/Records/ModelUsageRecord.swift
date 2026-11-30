/// One row of the `model_usage` table: one request Harmony sent to a model
/// provider, what it cost and why (docs/USAGE.md).
///
/// The server writes one row per request the harness or the model proxy
/// makes, failed ones included, and keeps them for ninety days. `harmony
/// usage` and `HSRHarmonyServer.usage` read them through the
/// `harmony-model-usage` query.
public struct ModelUsageRecord: Codable, Sendable, Equatable {
  public var owner: String
  /// Sorts in time order: the request's start in milliseconds, zero-padded,
  /// then a random suffix.
  public var call: String
  /// When the request started, in milliseconds since 1970.
  public var at: Int64
  /// What the request was for.
  public var purpose: ModelUsagePurpose
  /// The background job or step within the purpose: a memory job's kind
  /// (`mine`, `fold-work`, …) or nil.
  public var job: String?
  public var conversation: String?
  /// The assistant message a reply request belongs to.
  public var reply: String?
  /// The harness round, from 1; 0 for a request outside a round.
  public var round: Int64
  /// The attempt within the round, from 1; above 1 after a retried failure.
  public var attempt: Int64
  /// The provider service, such as `anthropic` or `openAI`.
  public var provider: String
  /// The model id the request named.
  public var model: String
  /// The model login that served it; nil for keys and Harmony-served models.
  public var login: String?
  /// `ok`, `failed` or `cancelled`.
  public var status: ModelUsageStatus
  /// The HTTP status when the provider refused the request.
  public var httpStatus: Int64?
  /// The failure, for a request that did not complete.
  public var error: String?
  /// Input tokens sent fresh: neither read from nor written to the cache.
  public var inputTokens: Int64
  /// Input tokens read from the prompt cache.
  public var cacheReadTokens: Int64
  /// Input tokens written to the prompt cache.
  public var cacheWriteTokens: Int64
  public var outputTokens: Int64
  /// The part of `outputTokens` spent reasoning, when the provider says.
  public var reasoningTokens: Int64
  /// What the request would cost at the provider's API prices, in
  /// millionths of a dollar: the same tokens on a subscription use its
  /// windows instead.
  public var costMicros: Int64
  /// From sending the request to its last byte.
  public var durationMs: Int64
  /// From sending the request to its first output, when it streamed.
  public var firstOutputMs: Int64?
  /// The messages, tools and system characters the request carried.
  public var messages: Int64
  public var tools: Int64
  public var systemCharacters: Int64
  /// The content blocks of every message, which Anthropic's cache lookback
  /// counts.
  public var blocks: Int64
  /// Fingerprints of the tool list and the system text: a change of either
  /// throws away every cached prefix after it.
  public var toolsHash: String
  public var systemHash: String
  /// The prompt cache lifetime requested: `5m`, `1h` or `off`.
  public var cacheLifetime: String
  /// Whether the cache served what it could (docs/USAGE.md, Cache diagnosis).
  public var cacheOutcome: PromptCacheOutcome
  /// Why it did not, for a miss.
  public var cacheCause: PromptCacheCause?
  /// What changed, for a break: `tools changed (+1/-0 tools; added …)`.
  public var cacheDetail: String?
  /// Input tokens the transcript's last request left cached that this one
  /// did not read: what it sent again because the cache broke.
  public var missedTokens: Int64
  /// The login's usage windows the provider reported with the response.
  public var windows: [LoginUsageWindow]?

  public init(
    owner: String, call: String, at: Int64, purpose: ModelUsagePurpose, job: String? = nil,
    conversation: String? = nil, reply: String? = nil, round: Int64 = 0, attempt: Int64 = 1, provider: String,
    model: String, login: String? = nil, status: ModelUsageStatus = .ok, httpStatus: Int64? = nil,
    error: String? = nil, inputTokens: Int64 = 0, cacheReadTokens: Int64 = 0, cacheWriteTokens: Int64 = 0,
    outputTokens: Int64 = 0, reasoningTokens: Int64 = 0, costMicros: Int64 = 0, durationMs: Int64 = 0,
    firstOutputMs: Int64? = nil, messages: Int64 = 0, tools: Int64 = 0, systemCharacters: Int64 = 0,
    blocks: Int64 = 0, toolsHash: String = "", systemHash: String = "", cacheLifetime: String = "off",
    cacheOutcome: PromptCacheOutcome = .uncached, cacheCause: PromptCacheCause? = nil, cacheDetail: String? = nil, missedTokens: Int64 = 0,
    windows: [LoginUsageWindow]? = nil
  ) {
    self.owner = owner
    self.call = call
    self.at = at
    self.purpose = purpose
    self.job = job
    self.conversation = conversation
    self.reply = reply
    self.round = round
    self.attempt = attempt
    self.provider = provider
    self.model = model
    self.login = login
    self.status = status
    self.httpStatus = httpStatus
    self.error = error
    self.inputTokens = inputTokens
    self.cacheReadTokens = cacheReadTokens
    self.cacheWriteTokens = cacheWriteTokens
    self.outputTokens = outputTokens
    self.reasoningTokens = reasoningTokens
    self.costMicros = costMicros
    self.durationMs = durationMs
    self.firstOutputMs = firstOutputMs
    self.messages = messages
    self.tools = tools
    self.systemCharacters = systemCharacters
    self.blocks = blocks
    self.toolsHash = toolsHash
    self.systemHash = systemHash
    self.cacheLifetime = cacheLifetime
    self.cacheOutcome = cacheOutcome
    self.cacheCause = cacheCause
    self.cacheDetail = cacheDetail
    self.missedTokens = missedTokens
    self.windows = windows
  }

  /// Every input token the request carried, cached or not.
  public var promptTokens: Int64 { inputTokens + cacheReadTokens + cacheWriteTokens }

  /// A call id that sorts by `at`.
  public static func callID(at: Int64, suffix: String) -> String {
    let digits = String(max(at, 0))
    return String(repeating: "0", count: max(0, 15 - digits.count)) + digits + "-" + suffix
  }
}

/// What a model request was for.
public enum ModelUsagePurpose: String, Codable, Sendable, CaseIterable {
  /// A Chat reply's rounds.
  case reply
  /// A Work reply's rounds.
  case work
  /// A subagent conversation's rounds.
  case subagent
  /// Summarizing a transcript that grew past its compaction point.
  case compaction
  /// Naming a conversation.
  case title
  /// The memory librarian's background jobs; `job` names which.
  case memory
  /// A device or agent calling a model through the server's model proxy.
  case proxy
  /// Anything not attributed.
  case other
}

/// How a model request ended.
public enum ModelUsageStatus: String, Codable, Sendable, CaseIterable {
  case ok
  case failed
  case cancelled
}

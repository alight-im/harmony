import AI
import Foundation
import HarmonyCore
import KwiftDB
import Logging
import ModelBoard

/// Records every model request the server makes: who it was for, what it
/// was for, what it cost and whether the prompt cache served it
/// (docs/USAGE.md).
///
/// The harness reports each request here (``ModelUsageRecording``), and so
/// does the model proxy. The ledger prices it, compares it with the last
/// request of the same transcript to say why the cache did not serve it,
/// logs one line, and writes a `model_usage` row. Nothing here throws:
/// a failed write is logged and the reply goes on.
public actor ModelUsageLedger: ModelUsageRecording {
  /// How long rows are kept: ninety days.
  public static let retention: Int64 = 90 * 86_400_000
  /// How often rows past ``retention`` are removed.
  static let pruneInterval: Duration = .seconds(3_600)
  /// The most transcripts whose last request is kept for diagnosis.
  static let transcriptLimit = 2_000

  private let server: SyncServer
  private let prices: ModelPrices?
  private let now: @Sendable () -> Int64
  private static let logger = Logger(label: "harmony.usage")
  /// Each transcript's last request, which the next one is diagnosed against.
  private var transcripts: [TranscriptKey: PromptCacheObservation] = [:]

  /// The requests that share one cached transcript: one conversation's (or
  /// one reply's) on one model.
  struct TranscriptKey: Hashable {
    var owner: String
    var transcript: String
    var model: String
  }

  public init(
    server: SyncServer, prices: ModelPrices?,
    now: @escaping @Sendable () -> Int64 = { Int64(Date().timeIntervalSince1970 * 1000) }
  ) {
    self.server = server
    self.prices = prices
    self.now = now
  }

  public func record(_ observation: ModelCallObservation) async {
    guard let scope = ModelLoginScope.current else {
      Self.logger.warning("model request made for no account; not recorded")
      return
    }
    let attribution = ModelUsageAttribution.current ?? ModelUsageAttribution(purpose: .other)
    let record = await row(for: observation, owner: scope.owner, conversation: scope.conversation, attribution: attribution)
    write(record)
  }

  /// Records a request the model proxy forwarded, whose usage it read from
  /// the provider's response.
  public func recordProxied(
    owner: String, provider: Service, model: String, usage: Usage?, started: Date, duration: Duration,
    served: ModelCallReceipt.Served, failure: String?
  ) async {
    let at = Self.milliseconds(started)
    var record = ModelUsageRecord(
      owner: owner, call: ModelUsageRecord.callID(at: at, suffix: Self.suffix()), at: at, purpose: .proxy,
      provider: provider.rawValue, model: model, login: served.login,
      status: failure == nil ? .ok : .failed, httpStatus: served.httpStatus.map(Int64.init), error: failure,
      durationMs: Self.milliseconds(duration), windows: served.windows)
    if let usage { await fill(&record, usage: usage, service: provider, model: model) }
    record.cacheOutcome = usage?.cacheReadTokens == nil && usage?.cacheWriteTokens == nil
      ? .uncached : (record.cacheReadTokens > 0 ? .hit : .cold)
    write(record)
  }

  /// Logs `record` and writes its row without holding up the request's
  /// caller: a reply's next round does not wait for the database.
  private func write(_ record: ModelUsageRecord) {
    Self.log(record)
    let server = server
    Task {
      do {
        try await server.call(.modelUsageRecord, record)
      } catch {
        Self.logger.error("model usage write failed", metadata: ["call": "\(record.call)", "error": "\(error)"])
      }
    }
  }

  /// Removes rows older than ``retention`` every ``pruneInterval`` until cancelled.
  public func run() async {
    while !Task.isCancelled {
      do {
        try await server.call(.modelUsagePrune, ModelUsagePrune(before: now() - Self.retention))
      } catch is CancellationError {
        return
      } catch {
        Self.logger.warning("model usage prune failed", metadata: ["error": "\(error)"])
      }
      do { try await Task.sleep(for: Self.pruneInterval) } catch { return }
    }
  }

  /// The row for `observation`, diagnosed against its transcript's last request.
  func row(
    for observation: ModelCallObservation, owner: String, conversation: String?,
    attribution: ModelUsageAttribution
  ) async -> ModelUsageRecord {
    let request = observation.request
    let remote = request.model.remoteIDs.first
    let service = remote?.service
    let modelID = remote?.id ?? "\(request.model.identity)"
    let at = Self.milliseconds(observation.started)
    let purpose: ModelUsagePurpose = observation.compaction ? .compaction : attribution.purpose
    let fingerprint: PromptFingerprint?
    do {
      fingerprint = try PromptFingerprint(request)
    } catch {
      // The row is still written, without its cache diagnosis.
      Self.logger.warning("model request fingerprint failed", metadata: ["error": "\(error)"])
      fingerprint = nil
    }
    var record = ModelUsageRecord(
      owner: owner, call: ModelUsageRecord.callID(at: at, suffix: Self.suffix()), at: at, purpose: purpose,
      job: attribution.job, conversation: conversation, reply: attribution.reply, round: Int64(observation.round),
      attempt: Int64(observation.attempt), provider: service?.rawValue ?? request.model.identity.provider.rawValue,
      model: modelID, login: observation.served.login, httpStatus: observation.served.httpStatus.map(Int64.init),
      durationMs: Self.milliseconds(observation.duration),
      firstOutputMs: observation.firstOutput.map { Self.milliseconds($0) },
      messages: Int64(request.messages.count), tools: Int64(request.tools.count),
      systemCharacters: Int64(request.instructions?.count ?? 0),
      blocks: Int64(fingerprint?.blockCount ?? 0),
      toolsHash: fingerprint.map { PromptFingerprint.hex($0.tools) } ?? "",
      systemHash: fingerprint.map { PromptFingerprint.hex($0.system) } ?? "",
      cacheLifetime: Self.lifetimeName(request.caching), windows: observation.served.windows)
    switch observation.ending {
    case .completed: record.status = .ok
    case .failed(let message): record.status = .failed; record.error = message
    case .cancelled: record.status = .cancelled
    }
    if let usage = observation.usage, let service { await fill(&record, usage: usage, service: service, model: modelID) }
    guard record.status == .ok, let fingerprint else { return record }
    // A reply's rounds share one transcript, and a conversation's replies
    // continue it. A background job's request (a title, a memory job) only
    // continues the last one of its kind when it extends its messages: the
    // rounds of one librarian edit do, the next job starts a new prompt.
    let replies: Set<ModelUsagePurpose> = [.reply, .work, .subagent]
    let continuing = replies.contains(purpose)
    let transcript: String? =
      continuing
      ? (conversation ?? attribution.reply)
      : "\(purpose.rawValue)/\(attribution.job ?? "")/\(conversation ?? "")"
    let key = transcript.map { TranscriptKey(owner: owner, transcript: $0, model: "\(record.provider)/\(modelID)") }
    var previous = key.flatMap { transcripts[$0] }
    if !continuing, let earlier = previous, fingerprint.firstChangedMessage(since: earlier.fingerprint) != nil {
      previous = nil
    }
    let verdict = PromptCacheDiagnosis.verdict(
      current: fingerprint, at: at, login: record.login, cacheRead: record.cacheReadTokens,
      lifetimeMs: Self.lifetimeMilliseconds(request.caching),
      reportsCache: observation.usage?.cacheReadTokens != nil || observation.usage?.cacheWriteTokens != nil,
      previous: previous)
    record.cacheOutcome = verdict.outcome
    record.cacheCause = verdict.cause
    record.cacheDetail = verdict.detail
    record.missedTokens = verdict.missedTokens
    if let key {
      if transcripts.count >= Self.transcriptLimit, transcripts[key] == nil {
        // The oldest go first: a transcript idle that long has expired anyway.
        let oldest = transcripts.sorted { $0.value.at < $1.value.at }.prefix(Self.transcriptLimit / 4)
        for (stale, _) in oldest { transcripts.removeValue(forKey: stale) }
      }
      transcripts[key] = PromptCacheObservation(
        fingerprint: fingerprint, at: at, login: record.login,
        cachedTokens: record.cacheReadTokens + record.cacheWriteTokens)
    }
    return record
  }

  /// Fills in `record`'s tokens, with fresh input apart from the cache, and its price.
  private func fill(_ record: inout ModelUsageRecord, usage: Usage, service: Service, model: String) async {
    let read = Int64(usage.cacheReadTokens ?? 0)
    let written = Int64(usage.cacheWriteTokens ?? 0)
    let reported = Int64(usage.inputTokens ?? 0)
    // Anthropic reports input without the cached tokens; the others count
    // them inside input (ModelPrice.micros).
    record.inputTokens = service == .anthropic ? reported : max(0, reported - read - written)
    record.cacheReadTokens = read
    record.cacheWriteTokens = written
    record.outputTokens = Int64(usage.outputTokens ?? 0)
    record.reasoningTokens = Int64(usage.reasoningTokens ?? 0)
    if let prices {
      record.costMicros = await prices.price(of: ModelRoute(provider: service.rawValue, model: model))
        .micros(of: usage, on: service)
    }
  }

  private static func log(_ record: ModelUsageRecord) {
    var metadata: Logger.Metadata = [
      "owner": "\(record.owner)", "purpose": "\(record.purpose.rawValue)", "model": "\(record.provider)/\(record.model)",
      "round": "\(record.round)", "status": "\(record.status.rawValue)", "fresh": "\(record.inputTokens)",
      "cache_read": "\(record.cacheReadTokens)", "cache_write": "\(record.cacheWriteTokens)",
      "output": "\(record.outputTokens)", "cost_micros": "\(record.costMicros)", "cache": "\(record.cacheOutcome.rawValue)",
      "ms": "\(record.durationMs)",
    ]
    if let job = record.job { metadata["job"] = "\(job)" }
    if let conversation = record.conversation { metadata["conversation"] = "\(conversation)" }
    if let cause = record.cacheCause {
      metadata["cause"] = "\(cause.rawValue)"
      metadata["missed"] = "\(record.missedTokens)"
      if let detail = record.cacheDetail { metadata["detail"] = "\(detail)" }
    }
    if let login = record.login { metadata["login"] = "\(login)" }
    logger.info("model call", metadata: metadata)
  }

  private static func lifetimeName(_ caching: PromptCaching?) -> String {
    switch caching?.lifetime {
    case .fiveMinutes?: "5m"
    case .oneHour?: "1h"
    case nil: "off"
    }
  }

  private static func lifetimeMilliseconds(_ caching: PromptCaching?) -> Int64? {
    switch caching?.lifetime {
    case .fiveMinutes?: 300_000
    case .oneHour?: 3_600_000
    case nil: nil
    }
  }

  private static func suffix() -> String { String(UUID().uuidString.lowercased().prefix(8)) }

  private static func milliseconds(_ date: Date) -> Int64 { Int64(date.timeIntervalSince1970 * 1000) }

  private static func milliseconds(_ duration: Duration) -> Int64 {
    duration.components.seconds * 1000 + duration.components.attoseconds / 1_000_000_000_000_000
  }
}

/// The arguments of `harmony-model-usage-prune`: removes the rows of
/// requests that started before `before`.
struct ModelUsagePrune: Codable, Sendable {
  var before: Int64
}

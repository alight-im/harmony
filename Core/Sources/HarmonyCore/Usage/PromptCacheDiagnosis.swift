/// Whether a request's prompt cache served what it could (docs/USAGE.md,
/// Cache diagnosis).
public enum PromptCacheOutcome: String, Codable, Sendable, CaseIterable {
  /// It read what its transcript's last request left cached, or, for a new
  /// transcript, some shared prefix.
  case hit
  /// The cache broke, but it still read some of it.
  case partial
  /// The cache broke and it read nothing.
  case miss
  /// A new transcript with nothing cached to read yet.
  case cold
  /// Caching was off, or the provider reports no cache figures.
  case uncached
}

/// Why a request's cache broke: the first difference from its transcript's
/// last request, in the order Claude Code checks them, or the time between
/// them when the prompt did not change.
public enum PromptCacheCause: String, Codable, Sendable, CaseIterable {
  /// Another login served it; a provider keeps one cache per account.
  case loginChanged
  /// The tool list changed, and every cached prefix follows it.
  case toolsChanged
  /// The system text changed, and the transcript's cache follows it.
  case systemChanged
  /// The reasoning effort or the cache lifetime or breakpoints changed.
  case settingsChanged
  /// Earlier messages changed (compaction, an edited or replaced turn).
  case historyRewritten
  /// More content blocks came after the last cache marker than Anthropic
  /// looks back over (``PromptCacheDiagnosis/lookbackBlocks``).
  case lookbackExceeded
  /// The prompt did not change, and more than the cache lifetime passed.
  case expired
  /// The prompt did not change within the lifetime: the provider dropped it.
  case serverSide
}

/// What one request left in the cache, as the next request of the same
/// transcript compares itself with.
public struct PromptCacheObservation: Sendable, Equatable {
  public var fingerprint: PromptFingerprint
  /// When the request started, in milliseconds since 1970.
  public var at: Int64
  public var login: String?
  /// The input tokens it read from and wrote to the cache: what the cache
  /// holds for the transcript after it.
  public var cachedTokens: Int64

  public init(fingerprint: PromptFingerprint, at: Int64, login: String?, cachedTokens: Int64) {
    self.fingerprint = fingerprint
    self.at = at
    self.login = login
    self.cachedTokens = cachedTokens
  }
}

/// A request's cache outcome, why it broke, and what changed.
public struct PromptCacheVerdict: Sendable, Equatable {
  public var outcome: PromptCacheOutcome
  public var cause: PromptCacheCause?
  /// Input tokens the earlier request left cached that this one did not read.
  public var missedTokens: Int64
  /// What changed, for people: `tools changed (+2/-0 tools: a, b)`,
  /// `system changed (+812 chars)`, `messages rewritten from 3`.
  public var detail: String?

  public init(outcome: PromptCacheOutcome, cause: PromptCacheCause? = nil, missedTokens: Int64 = 0, detail: String? = nil) {
    self.outcome = outcome
    self.cause = cause
    self.missedTokens = missedTokens
    self.detail = detail
  }
}

/// Judges a request's cache use against the last request of its transcript,
/// as Claude Code's prompt cache break detection does: the cache broke when
/// a request reads under 95% of what the transcript had cached and at least
/// 2,000 tokens less; the cause is the first part of the prompt that
/// changed, or, when none did, the time since the last request.
public enum PromptCacheDiagnosis {
  /// The share of the cached transcript a request must read.
  public static let keptShare = 0.95
  /// The fewest missed tokens that count as a break.
  public static let breakTokens: Int64 = 2_000
  /// How many content blocks before a cache marker Anthropic searches for an
  /// earlier cached prefix.
  public static let lookbackBlocks = 20

  /// - Parameters:
  ///   - current: The request's fingerprint.
  ///   - at: When it started, in milliseconds since 1970.
  ///   - login: The login that served it.
  ///   - cacheRead: Input tokens it read from the cache.
  ///   - lifetimeMs: The cache lifetime it asked for; nil when caching was off.
  ///   - reportsCache: Whether the provider reported cache figures.
  ///   - previous: The transcript's last request, or nil for a new one.
  public static func verdict(
    current: PromptFingerprint, at: Int64, login: String?, cacheRead: Int64, lifetimeMs: Int64?,
    reportsCache: Bool, previous: PromptCacheObservation?
  ) -> PromptCacheVerdict {
    guard reportsCache, lifetimeMs != nil || cacheRead > 0 else { return PromptCacheVerdict(outcome: .uncached) }
    guard let previous, previous.cachedTokens > 0 else {
      return PromptCacheVerdict(outcome: cacheRead > 0 ? .hit : .cold)
    }
    let missed = previous.cachedTokens - cacheRead
    guard Double(cacheRead) < Double(previous.cachedTokens) * keptShare, missed >= breakTokens else {
      return PromptCacheVerdict(outcome: .hit)
    }
    let (cause, detail) = Self.cause(current: current, at: at, login: login, lifetimeMs: lifetimeMs, previous: previous)
    return PromptCacheVerdict(outcome: cacheRead > 0 ? .partial : .miss, cause: cause, missedTokens: missed, detail: detail)
  }

  /// The first difference between the requests that throws the cache away.
  static func cause(
    current: PromptFingerprint, at: Int64, login: String?, lifetimeMs: Int64?, previous: PromptCacheObservation
  ) -> (PromptCacheCause, String?) {
    let before = previous.fingerprint
    if let login, let earlier = previous.login, login != earlier {
      return (.loginChanged, "login changed")
    }
    if current.tools != before.tools {
      let added = Set(current.toolHashes.keys).subtracting(before.toolHashes.keys).sorted()
      let removed = Set(before.toolHashes.keys).subtracting(current.toolHashes.keys).sorted()
      let changed = current.toolHashes.filter { name, hash in before.toolHashes[name].map { $0 != hash } ?? false }
        .keys.sorted()
      var parts = ["+\(added.count)/-\(removed.count) tools"]
      if !added.isEmpty { parts.append("added " + added.joined(separator: ", ")) }
      if !removed.isEmpty { parts.append("removed " + removed.joined(separator: ", ")) }
      if !changed.isEmpty { parts.append("changed " + changed.joined(separator: ", ")) }
      return (.toolsChanged, "tools changed (" + parts.joined(separator: "; ") + ")")
    }
    if current.system != before.system {
      let delta = current.systemCharacters - before.systemCharacters
      return (.systemChanged, "system changed (\(delta >= 0 ? "+" : "")\(delta) chars)")
    }
    if current.settings != before.settings { return (.settingsChanged, "effort or cache settings changed") }
    if let index = current.firstChangedMessage(since: before) {
      return (.historyRewritten, "messages rewritten from \(index)")
    }
    let added = current.blockCount - before.blockCount
    if added > lookbackBlocks {
      return (.lookbackExceeded, "\(added) blocks since the last cache marker (lookback \(lookbackBlocks))")
    }
    let gap = at - previous.at
    if let lifetimeMs, gap > lifetimeMs { return (.expired, "\(gap / 1000) s since the last request") }
    return (.serverSide, "prompt unchanged, \(gap / 1000) s since the last request")
  }
}

/// One row of the `prompt_caches` table: the prompt prefix one model's
/// replies were last sent with for one person, and until when the provider
/// still holds it in its cache.
///
/// Server-only: no query reads it. While the cache is warm, replies to that
/// model keep this prefix (the shared instructions and the tool list), so
/// the cached prefix stays valid, and newer instructions or memory are added
/// to the turn instead (docs/DATA.md, The prompt prefix).
public struct PromptCacheRecord: Codable, Sendable, Equatable {
  public var owner: String
  /// The model, as `provider/family/variant/version`.
  public var model: String
  /// The shared instructions (the agent section) the prefix holds.
  public var instructions: String
  /// The profile document those instructions were written with.
  public var profile: String
  /// The memory page index those instructions were written with.
  public var pages: String
  /// The names of the tools the prefix offers, sorted.
  public var tools: [String]
  /// When the provider drops the cached prefix, in milliseconds since 1970:
  /// the last request's time plus the provider's cache lifetime.
  public var expires: Int64
  public var updated: Int64
  /// How many `memory_history` entries the memory in `instructions`
  /// includes: every entry numbered below it. Nil for a pin written before
  /// entries were counted, which is used as if it had expired.
  public var memoryEntries: Int64?

  public init(
    owner: String, model: String, instructions: String, profile: String, pages: String, tools: [String],
    expires: Int64, updated: Int64, memoryEntries: Int64? = nil
  ) {
    self.owner = owner
    self.model = model
    self.instructions = instructions
    self.profile = profile
    self.pages = pages
    self.tools = tools
    self.expires = expires
    self.updated = updated
    self.memoryEntries = memoryEntries
  }
}

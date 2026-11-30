/// The arguments of `harmony-model-usage`: the caller's model requests from
/// `since` until `until`, oldest first, a page at a time (docs/USAGE.md,
/// Reading usage).
public struct ModelUsageQuery: Codable, Sendable, Equatable {
  /// The earliest request start, in milliseconds since 1970.
  public var since: Int64
  /// The request start to stop before; nil for now.
  public var until: Int64?
  /// Only this conversation's requests.
  public var conversation: String?
  /// The last call of the previous page: this page starts after it.
  public var after: String?
  /// At most this many rows; at most ``maximumLimit``.
  public var limit: Int?

  /// The most rows one page answers.
  public static let maximumLimit = 2_000

  public init(
    since: Int64, until: Int64? = nil, conversation: String? = nil, after: String? = nil, limit: Int? = nil
  ) {
    self.since = since
    self.until = until
    self.conversation = conversation
    self.after = after
    self.limit = limit
  }
}

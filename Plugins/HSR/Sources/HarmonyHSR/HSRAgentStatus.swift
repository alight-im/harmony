// HSR script SDK: part of the HarmonyHSR module every Work script imports.
/// Where a sub-agent stands (docs/DATA.md, Sub-agents).
public struct HSRAgentStatus: Codable, Sendable, Equatable {
  public var id: String
  public var name: String
  /// `working` while a reply runs, `idle` once it ended.
  public var state: String
  /// Its last reply, at most 4,000 characters; nil before one.
  public var reply: String?
  /// Why its last reply failed, if it did.
  public var failure: String?

  public init(id: String, name: String, state: String, reply: String? = nil, failure: String? = nil) {
    self.id = id
    self.name = name
    self.state = state
    self.reply = reply
    self.failure = failure
  }
}

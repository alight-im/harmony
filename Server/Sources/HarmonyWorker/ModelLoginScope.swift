/// The account, and the conversation if any, whose model requests are being
/// made: replies, titles and memory jobs set it around their model calls, and
/// the transport that signs requests picks a login of that account
/// (docs/DATA.md, Model logins).
public struct ModelLoginScope: Sendable, Equatable {
  public var owner: String
  public var conversation: String?
  /// The one login to use, skipping rotation and affinity: listing the
  /// models a login serves asks with that login alone.
  public var login: String?

  public init(owner: String, conversation: String? = nil, login: String? = nil) {
    self.owner = owner
    self.conversation = conversation
    self.login = login
  }

  /// The scope of the model calls the current task makes.
  @TaskLocal public static var current: ModelLoginScope?
}

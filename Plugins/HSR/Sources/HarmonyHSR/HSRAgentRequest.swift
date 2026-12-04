// HSR script SDK: part of the HarmonyHSR module every Work script imports.
/// The arguments of one `HSR.agents` operation, as its host reads them.
public struct HSRAgentRequest: Codable, Sendable {
  public var agent: String?
  public var name: String?
  /// The task of a spawn, the message of a steer, or what a models list
  /// searches for.
  public var text: String?
  public var model: String?
  public var effort: String?
  public var seconds: Int?
  public var interrupts: Bool?
  /// Whether a spawned sub-agent works in the main agent's folder; nil takes
  /// the account's choice.
  public var sharesFolder: Bool?

  public init(
    agent: String? = nil, name: String? = nil, text: String? = nil, model: String? = nil, effort: String? = nil,
    seconds: Int? = nil, interrupts: Bool? = nil, sharesFolder: Bool? = nil
  ) {
    self.sharesFolder = sharesFolder
    self.agent = agent
    self.name = name
    self.text = text
    self.model = model
    self.effort = effort
    self.seconds = seconds
    self.interrupts = interrupts
  }
}

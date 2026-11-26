/// The arguments of one `HSR.agents` operation, as its host reads them.
public struct HSRAgentRequest: Codable, Sendable {
  public var agent: String?
  public var name: String?
  /// The task of a spawn, or the message of a steer.
  public var text: String?
  public var model: String?
  public var effort: String?
  public var seconds: Int?

  public init(
    agent: String? = nil, name: String? = nil, text: String? = nil, model: String? = nil, effort: String? = nil,
    seconds: Int? = nil
  ) {
    self.agent = agent
    self.name = name
    self.text = text
    self.model = model
    self.effort = effort
    self.seconds = seconds
  }
}

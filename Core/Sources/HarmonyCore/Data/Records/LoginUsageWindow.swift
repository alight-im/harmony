/// One usage window of a model login, as its provider last reported it.
public struct LoginUsageWindow: Codable, Sendable, Equatable {
  /// The provider's name for it: `5h`, `7d` or `7d_opus` for Claude,
  /// `primary` or `secondary` for OpenAI.
  public var name: String
  /// Percent of the window used; above 100 when over.
  public var used: Double
  /// When the window starts over, in milliseconds since 1970, if known.
  public var resets: Int64?
  /// The window's length in minutes, if known.
  public var minutes: Int64?

  public init(name: String, used: Double, resets: Int64? = nil, minutes: Int64? = nil) {
    self.name = name
    self.used = used
    self.resets = resets
    self.minutes = minutes
  }

  /// Whether this window limits the requested model. With no model, only
  /// shared windows apply, for example when listing available models.
  public func applies(to model: String?, provider: ModelLoginProvider) -> Bool {
    guard provider == .claude else { return true }
    let parts = name.lowercased().split { !$0.isLetter && !$0.isNumber }
    guard let family = parts.first(where: { ["fable", "opus", "sonnet", "haiku"].contains($0) })
    else { return true }
    guard let model else { return false }
    return model.lowercased().split { !$0.isLetter && !$0.isNumber }.contains(family)
  }
}

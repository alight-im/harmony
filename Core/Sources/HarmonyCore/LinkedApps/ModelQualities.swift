/// What a model is good at, on a scale of 0 to 100, as the catalog rates it
/// (docs/LINKED_APPS.md, Choosing models). A linked app asks for a model by
/// need and Harmony picks by these; neither ever names a model.
public struct ModelQualities: Codable, Sendable, Hashable {
  /// How well it reviews code: finds real defects and reports few false ones.
  public var codeReview: Int
  /// How far it reasons: the quality a security review leans on.
  public var reasoning: Int
  /// How quickly it answers a short request.
  public var speed: Int
  /// Whether it can call tools, and so read files around a change.
  public var usesTools: Bool

  public init(codeReview: Int, reasoning: Int, speed: Int, usesTools: Bool) {
    self.codeReview = codeReview
    self.reasoning = reasoning
    self.speed = speed
    self.usesTools = usesTools
  }
}

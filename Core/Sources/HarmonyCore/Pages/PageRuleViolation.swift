/// A page that breaks one of the rules every stored page keeps (docs/PAGES.md,
/// The typed form). Its description names the rule and, where there is one,
/// the block.
public struct PageRuleViolation: Error, Sendable, Equatable, CustomStringConvertible {
  /// What is wrong, as a person or a model reads it.
  public var description: String

  public init(_ description: String) { self.description = description }
}

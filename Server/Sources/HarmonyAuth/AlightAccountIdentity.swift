/// Who an Alight Account access token signs in as.
public struct AlightAccountIdentity: Sendable, Equatable {
  /// The verified personal or selected work subject that owns this account.
  public var subject: String
  /// The Alight programs the token carries, sorted (`internal-developer`, …).
  public var programs: [String]

  public init(subject: String, programs: [String]) {
    self.subject = subject
    self.programs = programs
  }
}

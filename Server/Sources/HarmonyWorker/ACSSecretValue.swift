/// What ACS Secrets holds under one name (``ACSSecretReader``).
public enum ACSSecretValue: Sendable, Equatable {
  /// The secret's newest version, as text.
  case text(String)
  /// ACS has no secret of that name.
  case notSet
  /// The secret exists but is disabled, so it resolves to nothing.
  case disabled
}

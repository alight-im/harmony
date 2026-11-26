/// The voice Harmony speaks in, chosen in settings and synced with the
/// account's preferences (docs/DATA.md, Personality).
///
/// A personality decides the voice of everything the model reads: the
/// instructions (`agent.<personality>` prompt sections) and the voice the
/// librarian writes the memory in.
public enum Personality: String, Codable, CaseIterable, Sendable {
  /// Cold and concise.
  case professional
  /// Warm and nice to talk to; the default.
  case friendly
  /// Very excited, warm and fun.
  case enthusiastic

  /// The personality an unset `preferences.personality` means.
  public static let standard = Personality.friendly

  /// The name in the settings picker.
  public var title: String {
    switch self {
    case .professional: "Professional"
    case .friendly: "Friendly"
    case .enthusiastic: "Enthusiastic"
    }
  }

  /// The line under the name in the settings picker.
  public var details: String {
    switch self {
    case .professional: "Cold and concise. Answers the question, nothing more."
    case .friendly: "Warm and nice to talk to."
    case .enthusiastic: "Very excited, warm and fun."
    }
  }

  /// The reply's prompt section in this personality.
  public var promptSection: String { "agent.\(rawValue)" }
}

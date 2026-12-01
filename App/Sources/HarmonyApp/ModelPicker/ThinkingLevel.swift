import ModelBoard

/// How a reasoning effort string from the catalog is shown: its name and
/// one-line explanation come from ModelBoard (``ReasoningEffortName``), the
/// same everywhere an effort is named.
struct ThinkingLevel: Equatable, Identifiable {
  /// The effort string stored in conversations and preferences.
  let id: String

  /// Whether the level means "no extra reasoning".
  var isInstant: Bool { id == "instant" }

  /// The name shown in the picker and on the chip.
  var displayName: String { ReasoningEffortName.displayName(of: id) }

  /// One line under the name, when there is one.
  var subtitle: String? { ReasoningEffortName.summary(of: id) }

  init(_ id: String) { self.id = id }
}

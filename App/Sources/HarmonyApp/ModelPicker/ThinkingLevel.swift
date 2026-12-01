/// How a reasoning effort string from the catalog is shown.
///
/// The catalog's `reasoningEfforts` are provider strings such as `instant`,
/// `low` or `xhigh`; this gives them the names and one-line explanations the
/// picker has always used. Unknown strings are capitalized.
struct ThinkingLevel: Equatable, Identifiable {
  /// The effort string stored in conversations and preferences.
  let id: String

  /// Whether the level means "no extra reasoning".
  var isInstant: Bool { id == "instant" }

  /// The name shown in the picker and on the chip.
  var displayName: String {
    switch id {
    case "auto": "Default"
    case "instant": "Instant"
    case "minimal": "Minimal"
    case "low": "Low"
    case "medium": "Medium"
    case "high": "High"
    case "xhigh": "Extra High"
    case "max": "Max"
    default: id.prefix(1).uppercased() + id.dropFirst()
    }
  }

  /// One line under the name, when there is one.
  var subtitle: String? {
    switch id {
    case "auto": "The model sets its own reasoning"
    case "instant": "Fast, no extra thinking"
    case "minimal": "Lightest reasoning"
    case "low": "Quick, light reasoning"
    case "medium": "Balanced depth and speed"
    case "high": "Deep reasoning for complex tasks"
    case "xhigh": "Deeper reasoning for hard problems"
    case "max": "Maximum reasoning budget"
    default: nil
    }
  }

  init(_ id: String) { self.id = id }
}

import Foundation
import ModelBoard

/// How a reasoning effort such as `high` is named in the UI.
enum EffortLabel {
  /// The name of `effort`, as ModelBoard names it; `nil` is the model's
  /// default.
  static func label(_ effort: String?) -> String {
    guard let effort, !effort.isEmpty else { return "Default" }
    return ReasoningEffortName.displayName(of: effort)
  }

  /// The level to keep when the model changes: `current` if the new model
  /// offers it, otherwise `nil`.
  static func kept(_ current: String?, offered: [String]) -> String? {
    current.flatMap { offered.contains($0) ? $0 : nil }
  }
}

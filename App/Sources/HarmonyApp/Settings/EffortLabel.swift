import Foundation

/// How a reasoning effort such as `high` is named in the UI.
enum EffortLabel {
  /// The label of `effort`, capitalized; `nil` is the model's default.
  static func label(_ effort: String?) -> String {
    guard let effort, !effort.isEmpty else { return "Default" }
    return effort.prefix(1).uppercased() + effort.dropFirst().replacingOccurrences(of: "_", with: " ")
  }

  /// The level to keep when the model changes: `current` if the new model
  /// offers it, otherwise `nil`.
  static func kept(_ current: String?, offered: [String]) -> String? {
    current.flatMap { offered.contains($0) ? $0 : nil }
  }
}

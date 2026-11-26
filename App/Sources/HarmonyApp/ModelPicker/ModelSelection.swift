import Foundation
import HarmonyCore

/// The model and thinking level a conversation answers with right now.
///
/// What the picker chose wins, then the conversation's own, then the account's
/// home model. A level the model does not offer is dropped.
struct ModelSelection: Equatable {
  /// The model, or `nil` before preferences and the conversation say.
  var route: ModelRoute?
  /// The thinking level, or `nil` for the model's default.
  var thinking: String?

  /// Resolves the selection from its three sources.
  ///
  /// - Parameters:
  ///   - chosen: What the picker set on the conversation model.
  ///   - conversation: The stored conversation's route and level.
  ///   - home: The preferences' home model and level.
  ///   - efforts: The levels `route` accepts, to drop one it does not.
  static func resolve(
    chosen: ModelSelection,
    conversation: ModelSelection,
    home: ModelSelection,
    efforts: (ModelRoute) -> [String]
  ) -> ModelSelection {
    let route = chosen.route ?? conversation.route ?? home.route
    guard let route else { return ModelSelection(route: nil, thinking: nil) }
    // The level follows the source that supplied the route, unless the picker chose one.
    let source = chosen.route != nil ? chosen : conversation.route != nil ? conversation : home
    let thinking = chosen.thinking ?? source.thinking
    let offered = efforts(route)
    return ModelSelection(route: route, thinking: thinking.flatMap { offered.contains($0) ? $0 : nil })
  }

  /// The level to use after switching to a model that offers `efforts`: the
  /// current one when still offered, else `instant`, else the first.
  static func level(keeping current: String?, offered efforts: [String]) -> String? {
    if let current, efforts.contains(current) { return current }
    return efforts.contains("instant") ? "instant" : efforts.first
  }
}

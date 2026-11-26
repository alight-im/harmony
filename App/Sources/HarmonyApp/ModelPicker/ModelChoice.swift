import HarmonyClient
import HarmonyCore

/// The picker's view of one conversation: what it answers with now and how a
/// choice is written to it.
@MainActor
struct ModelChoice {
  let conversation: ConversationModel
  let app: AppModel

  /// The model and level in effect: the picker's choice, else the
  /// conversation's, else the account's home model.
  var selection: ModelSelection {
    ModelSelection.resolve(
      chosen: ModelSelection(route: conversation.modelRoute, thinking: conversation.thinking),
      conversation: ModelSelection(
        route: conversation.conversation?.modelRoute, thinking: conversation.conversation?.thinking),
      home: ModelSelection(route: app.preferences.homeModel, thinking: app.preferences.homeThinking),
      efforts: { app.catalog.reasoningEfforts(for: $0) }
    )
  }

  /// The levels the model in effect offers.
  var efforts: [String] { selection.route.map { app.catalog.reasoningEfforts(for: $0) } ?? [] }

  /// The levels to show: the model's, or just `instant` when it has none.
  var variants: [ThinkingLevel] {
    efforts.isEmpty ? [ThinkingLevel("instant")] : efforts.map(ThinkingLevel.init)
  }

  /// The level in use: the chosen one, `instant` when none was, or the
  /// model's first when it does not take that, so a model is never given a
  /// level it rejects.
  var effectiveThinking: String {
    let chosen = selection.thinking ?? "instant"
    guard !efforts.isEmpty, !efforts.contains(chosen) else { return chosen }
    return efforts.first ?? chosen
  }

  /// The level in use, named.
  var effectiveLevel: ThinkingLevel { ThinkingLevel(effectiveThinking) }

  /// The name for the chip.
  var modelName: String {
    selection.route.map { app.catalog.prettyName(for: $0) } ?? "Model"
  }

  /// The chip's effort label, `nil` when thinking is off (`instant`).
  var chipEffortLabel: String? {
    effectiveLevel.isInstant ? nil : effectiveLevel.displayName
  }

  /// The favorite for the model in effect.
  var activeFavorite: FavoriteModel? {
    guard let route = selection.route else { return nil }
    return app.preferences.favorites.first { $0.route.v2 == route.v2 }
  }

  /// Whether this is a new chat that has not been sent yet. Its model is the
  /// account's home model, which every device shares.
  var isNewChat: Bool { conversation.conversation == nil && conversation.messages.isEmpty }

  /// Answers with `route` from now on, at `thinking` or the nearest level it
  /// offers. In a new chat this sets the home model, on every device.
  func select(_ route: ModelRoute, thinking: String? = nil) {
    let offered = app.catalog.reasoningEfforts(for: route)
    let level = ModelSelection.level(keeping: thinking ?? effectiveThinking, offered: offered)
    if isNewChat {
      app.save(PreferenceEdit(.home(route, thinking: level)))
      return
    }
    conversation.choose(route, thinking: level)
  }

  /// Keeps the model and answers at `level`. In a new chat this sets the
  /// home model's level, on every device.
  func setThinking(_ level: String) {
    if isNewChat {
      app.save(PreferenceEdit(.home(selection.route, thinking: level)))
      return
    }
    conversation.choose(conversation.modelRoute ?? selection.route, thinking: level)
  }

  /// Fixes the model in effect on the conversation, so a send carries the
  /// model the chip shows rather than leaving the server to pick.
  func pinSelection() {
    // A conversation whose row names a model answers with it already.
    guard conversation.conversation?.modelRoute == nil, conversation.modelRoute == nil, let route = selection.route else { return }
    conversation.modelRoute = route
    conversation.thinking = effectiveThinking
  }
}

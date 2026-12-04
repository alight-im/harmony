/// What the main surface shows.
enum AppRoute: Hashable {
  /// The new-chat screen: the greeting and the composer.
  case home
  /// A conversation, and the project a new one is made in (nil for none).
  case conversation(id: String, project: String?)
  /// The projects page.
  case projects
  /// The Work page: every work conversation.
  case work
  /// The library page.
  case library
  /// The images page.
  case images
  /// The Apps page: plugins and skills.
  case apps
  /// Paper, the account's pages (docs/PAPER.md).
  case paper
}

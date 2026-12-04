/// What the main surface shows.
enum AppRoute: Hashable {
  /// The touch Home tab: recent conversations and quick ways back in.
  case overview
  /// The signed-in account’s Chat Bot and its task history.
  case bot
  /// Settings when Customize is opened as a pinned tab.
  case customize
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
  /// An installed app pinned to the tab bar.
  case plugin(String)
  /// Paper, the account's pages (docs/PAPER.md).
  case paper
  /// The memory profile and pages.
  case memory
  /// The touch More tab's grid of secondary surfaces.
  case more
}

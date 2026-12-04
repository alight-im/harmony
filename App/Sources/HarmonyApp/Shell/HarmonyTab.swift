/// The bottom tab bar's sections on touch devices, arranged after the
/// assistant apps people already know: a home surface, the assistant itself,
/// coding work, and a grid for everything else. Catalyst and macOS keep the
/// sidebar's page rows instead.
enum HarmonyTab: String, CaseIterable, Hashable {
  /// Jump back into recent conversations and reach the assistant's surfaces.
  case home
  /// New chats and ordinary assistant conversations.
  case assistant
  /// Coding and computer work.
  case work
  /// Projects, Paper, Images, Apps, Library and personalization.
  case more

  var title: String {
    switch self {
    case .home: "Home"
    case .assistant: "AlightBot"
    case .work: "Codex"
    case .more: "More"
    }
  }

  /// The tab's icon. The bar is icon-only; these SF Symbols stand in for
  /// product glyphs without copying another app's artwork.
  var systemImage: String {
    switch self {
    case .home: "house"
    case .assistant: "cloud"
    case .work: "chevron.left.forwardslash.chevron.right"
    case .more: "circle.grid.2x2"
    }
  }
}

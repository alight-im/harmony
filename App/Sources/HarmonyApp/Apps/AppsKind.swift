/// Which half of the Apps page is showing, picked from the title menu.
enum AppsKind: String, CaseIterable, Identifiable, Hashable {
  case apps
  case skills

  var id: Self { self }

  /// The page title.
  var title: String {
    switch self {
    case .apps: "Apps"
    case .skills: "Skills"
    }
  }

  /// The search field's placeholder.
  var searchPrompt: String {
    switch self {
    case .apps: "Search Apps"
    case .skills: "Search skills"
    }
  }
}

/// What a search looks through: everything, or one kind of result.
enum SearchScope: String, CaseIterable, Identifiable {
  case all = "All"
  case chats = "Chats"
  case images = "Images"
  case documents = "Documents"

  var id: Self { self }

  /// Whether results of `kind` show under this scope.
  func includes(_ kind: SearchResult.Kind) -> Bool {
    switch self {
    case .all: true
    case .chats: kind == .chat
    case .images: kind == .image
    case .documents: kind == .document
    }
  }
}

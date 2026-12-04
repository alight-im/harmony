import SwiftUI

/// A destination available in the More grid and as a pinned tab.
enum MoreDestination: String, CaseIterable, Hashable {
  case space, projects, images, plugins, customize, library, memory, work

  var title: String {
    switch self {
    case .work: "Work"
    case .space: "Space"
    case .projects: "Projects"
    case .images: "Images"
    case .plugins: "Plugins"
    case .customize: "Customize"
    case .library: "Library"
    case .memory: "Memory"
    }
  }

  var symbol: String {
    switch self {
    case .work: "hammer"
    case .space: "doc.on.doc.fill"
    case .projects: "folder.fill"
    case .images: "photo.stack.fill"
    case .plugins: "puzzlepiece.extension.fill"
    case .customize: "slider.horizontal.3"
    case .library: "books.vertical.fill"
    case .memory: "brain.head.profile"
    }
  }

  var color: Color {
    switch self {
    case .work: .orange
    case .space: .yellow
    case .projects, .library: .blue
    case .images: .cyan
    case .plugins: .mint
    case .customize: .purple
    case .memory: .pink
    }
  }

  var route: AppRoute {
    switch self {
    case .work: .work
    case .space: .paper
    case .projects: .projects
    case .images: .images
    case .plugins: .apps
    case .customize: .customize
    case .library: .library
    case .memory: .memory
    }
  }

  /// Restores known cards once and appends any introduced since the order was saved.
  static func ordered(_ saved: String) -> [Self] {
    var seen = Set<Self>()
    return (saved.split(separator: ",").compactMap { Self(rawValue: String($0)) } + allCases)
      .filter { seen.insert($0).inserted }
  }
}

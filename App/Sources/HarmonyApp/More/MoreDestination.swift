import SwiftUI

/// A destination available in the More grid and as a pinned tab.
enum MoreDestination: String, CaseIterable, Hashable, Identifiable {
  case paper, projects, images, plugins, customize, space, work

  var id: String { rawValue }

  var title: String {
    switch self {
    case .work: "Work"
    case .paper: "Paper"
    case .projects: "Projects"
    case .images: "Images"
    case .plugins: "Plugins"
    case .customize: "Customize"
    case .space: "Space"
    }
  }

  var symbol: String {
    switch self {
    case .work: "hammer"
    case .paper: "doc.on.doc.fill"
    case .projects: "folder.fill"
    case .images: "photo.stack.fill"
    case .plugins: "puzzlepiece.extension.fill"
    case .customize: "slider.horizontal.3"
    case .space: "books.vertical.fill"
    }
  }

  var color: Color {
    switch self {
    case .work: .orange
    case .paper: .yellow
    case .projects, .space: .blue
    case .images: .cyan
    case .plugins: .mint
    case .customize: .purple
    }
  }

  var route: AppRoute {
    switch self {
    case .work: .work
    case .paper: .paper
    case .projects: .projects
    case .images: .images
    case .plugins: .apps
    case .customize: .customize
    case .space: .library
    }
  }

  /// Restores known cards once and appends any introduced since the order was saved.
  static func ordered(_ saved: String) -> [Self] {
    var seen = Set<Self>()
    return (saved.split(separator: ",").compactMap { Self(rawValue: String($0)) } + allCases)
      .filter { seen.insert($0).inserted }
  }
}

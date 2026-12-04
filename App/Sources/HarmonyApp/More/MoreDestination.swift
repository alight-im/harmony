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
    case .paper: .orange
    case .projects: .blue
    case .plugins: .purple
    case .space: .teal
    case .work: .indigo
    case .images: .pink
    case .customize: .secondary
    }
  }

  var isVisible: Bool { self != .images && self != .customize }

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
      .filter { $0.isVisible && seen.insert($0).inserted }
  }
}

/// The account's shortcut order keeps hidden IDs after a divider so that
/// pinned tabs can stay pinned and newly installed apps can still appear.
/// Built-ins have enum IDs and installed apps always use the "app/" prefix.
struct MoreOrder: Equatable {
  private static let divider = "-"
  let visible: [String]
  let hidden: Set<String>

  init(visible: [String], hidden: Set<String>) {
    self.visible = visible.filter { !hidden.contains($0) }
    self.hidden = hidden
  }

  init(saved: [String]) {
    let split = saved.firstIndex(of: Self.divider) ?? saved.endIndex
    visible = Array(saved[..<split])
    hidden = Set(saved[split...].dropFirst())
  }

  /// Moves the selected cards relative to a stable ID, including nonadjacent selections.
  func moving(_ sources: [String], before target: String?) -> [String] {
    let moving = Set(sources)
    let lifted = visible.filter { moving.contains($0) }
    var order = visible.filter { !moving.contains($0) }
    if let target {
      guard let index = order.firstIndex(of: target) else { return visible }
      order.insert(contentsOf: lifted, at: index)
    } else {
      order.append(contentsOf: lifted)
    }
    return order
  }

  var saved: [String] {
    hidden.isEmpty ? visible : visible + [Self.divider] + hidden.sorted()
  }
}

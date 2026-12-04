import HarmonyCore

/// Stable identity for the horizontal switcher. AI has no browser profile.
enum BrowserStripItem: Hashable, Identifiable {
  case ai
  case space(String)
  var id: Self { self }

  static func items(_ library: BrowserIndex) -> [Self] {
    let spaces = library.ordered
    return spaces.filter { $0.order < 0 }.map { .space($0.id) }
      + [.ai] + spaces.filter { $0.order >= 0 }.map { .space($0.id) }
  }

  /// Moves one place, preserving AI as the origin of the strip.
  func reordered(in library: BrowserIndex, by step: Int) -> [BrowserEntry.Space] {
    var strip = Self.items(library)
    guard let start = strip.firstIndex(of: self), strip.indices.contains(start + step) else { return [] }
    strip.swapAt(start, start + step)
    guard let zero = strip.firstIndex(of: .ai) else { return [] }
    return strip.enumerated().compactMap { index, item in
      guard case .space(let id) = item, var space = library.spaces[id], space.order != index - zero else { return nil }
      space.order = index - zero
      return space
    }
  }
}

import HarmonyClient
import Foundation
import HarmonyCore

/// Rebases the edits made on this device onto a version of the page stored
/// elsewhere meanwhile (PAPER.md, Saving and changes from elsewhere).
///
/// Both sides started from the same `base`. Each field and each block takes
/// the side that changed it; when both changed the same one, this device's
/// change wins, because it is saved last (last write wins). Blocks are
/// matched by id, so an agent rewriting one paragraph and the person typing
/// in another both keep their work, with nothing to settle by hand.
enum PaperMerge {
  /// `mine` and `theirs`, both made from `base`, as one state.
  static func merged(base: PaperPageState, mine: PaperPageState, theirs: PaperPageState) -> PaperPageState {
    var result = theirs
    if mine.title != base.title { result.title = mine.title }
    if mine.icon != base.icon { result.icon = mine.icon }
    if mine.parent != base.parent || mine.order != base.order {
      result.parent = mine.parent
      result.order = mine.order
    }
    result.lines = PaperOutline.normalized(lines(base: base.lines, mine: mine.lines, theirs: theirs.lines))
    return result
  }

  /// The merged lines: their order, with the lines added or moved here
  /// placed after the line they follow here, and the lines deleted here
  /// gone.
  static func lines(base: [PaperLine], mine: [PaperLine], theirs: [PaperLine]) -> [PaperLine] {
    let baseByID = Dictionary(base.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    let mineByID = Dictionary(mine.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    let theirIDs = Set(theirs.map(\.id))
    // Where each line sat among the lines both base and mine still have:
    // a line whose neighbour above changed was moved here.
    let mineAbove = linesAbove(in: mine) { baseByID[$0] != nil }
    let baseAbove = linesAbove(in: base) { mineByID[$0] != nil }
    let movedHere = Set(mine.compactMap { (line: PaperLine) -> String? in
      guard let old = baseByID[line.id] else { return nil }
      return mineAbove[line.id] != baseAbove[line.id] || old.depth != line.depth ? line.id : nil
    })

    // Their lines, without the ones deleted or moved here, each with the
    // content of the side that changed it.
    var result: [PaperLine] = theirs.compactMap { (their: PaperLine) -> PaperLine? in
      guard let original = baseByID[their.id] else { return their }
      guard let my = mineByID[their.id] else { return nil }
      if movedHere.contains(their.id) { return nil }
      return hasSameContent(my, original) ? their : my
    }
    // The lines placed here: new ones, moved ones, and ones changed here
    // that were deleted there (the later edit keeps them).
    var placed = Set(result.map(\.id))
    for (index, my) in mine.enumerated() where !placed.contains(my.id) {
      let original = baseByID[my.id]
      let isNew = original == nil
      let changedButDeletedThere = original.map { !theirIDs.contains(my.id) && !hasSameContent(my, $0) } ?? false
      guard isNew || movedHere.contains(my.id) || changedButDeletedThere else { continue }
      var line = my
      if let original, let their = theirs.first(where: { $0.id == my.id }), hasSameContent(my, original) {
        // Moved here, edited there: their words at my place.
        line = their
        line.depth = my.depth
      }
      let anchor = mine[..<index].reversed().first { placed.contains($0.id) }
      let position = anchor.flatMap { anchor in result.firstIndex { $0.id == anchor.id } }.map { $0 + 1 } ?? 0
      result.insert(line, at: position)
      placed.insert(line.id)
    }
    return result
  }

  /// For each line of `lines`, the nearest line above it that `counts`.
  private static func linesAbove(in lines: [PaperLine], counting counts: (String) -> Bool) -> [String: String] {
    var above: [String: String] = [:]
    var last: String?
    for line in lines where counts(line.id) {
      if let last { above[line.id] = last }
      last = line.id
    }
    return above
  }

  /// Whether two versions of a block say the same, wherever they sit.
  private static func hasSameContent(_ one: PaperLine, _ other: PaperLine) -> Bool {
    one.kind == other.kind && one.text == other.text && one.checked == other.checked && one.open == other.open
  }
}

import Foundation
import HarmonyClient
import HarmonyCore
import Logging
import Observation

/// One page open in Paper: its editable state, its undo history, the
/// keyboard focus among its blocks, and saving (PAPER.md, A page).
///
/// Edits change the document at once and bump ``revision``; the page view
/// saves half a second after the last one, and when it closes. Each save
/// carries the version it was made on, so a change made elsewhere first is
/// never overwritten unseen: it becomes a ``conflict`` the person settles.
@MainActor
@Observable
final class PaperDocument {
  let pageID: String
  /// The page as last stored, from the pages subscription.
  private(set) var stored: PageRecord
  var title: String
  var icon: String?
  /// The page it sits under; nil at the top.
  private(set) var parent: String?
  /// Its position among its siblings.
  private(set) var order: Double
  /// The blocks, flat (``PaperOutline``).
  var lines: [PaperLine]

  /// Bumped on every change made here; the page view saves once it settles.
  private(set) var revision = 0
  private var savedRevision = 0
  /// The stored version the edits here are made on.
  private var baseVersion: Int64
  /// The version a save in flight was made on, while one is.
  private var savingFrom: Int64?
  /// A version stored elsewhere while this page had unsaved edits.
  private(set) var conflict: PageRecord?
  /// The last save's failure, with the real error.
  private(set) var failure: String?
  /// Whether the page was deleted while open.
  private(set) var isDeleted = false

  /// Where the keyboard focus should go next; the target's view takes it.
  private(set) var focusRequest: PaperFocusRequest?
  /// The block whose text view has the keyboard, set by that view.
  var focusedLineID: String?
  /// Whether the title has the keyboard.
  var isTitleFocused = false
  /// The styles on the focused block's selection, for the formatting toolbar.
  var selectionStyles: Set<PaperTextStyle> = []
  /// The page a mention under the cursor links to (PAPER.md, Editing).
  var mentionUnderCursor: String?
  /// The focused block's text view, for the formatting toolbar.
  @ObservationIgnored weak var activeEditor: (any PaperTextEditing)?
  /// A slash command being typed.
  private(set) var slashQuery: PaperSlashQuery?

  /// Whether blocks show selection circles (PAPER.md, Selecting and moving blocks).
  var isSelecting = false {
    didSet { if !isSelecting { selection = [] } }
  }
  /// The blocks selected while ``isSelecting``.
  var selection: Set<String> = []

  private var undoStack: [PaperDocumentSnapshot] = []
  private var redoStack: [PaperDocumentSnapshot] = []
  /// The block typing last changed, so typing on in it is one undo step.
  private var typingLineID: String?
  private var focusTokens = 0

  /// The account's pages, for child pages and page titles.
  let library: PaperLibrary
  private var connection: HarmonyConnection { library.connection }
  private var minter: Minter { library.minter }
  private static let logger = Logger(label: "harmony.paper")

  init(page: PageRecord, library: PaperLibrary) {
    pageID = page.page
    stored = page
    title = page.title
    icon = page.icon
    parent = page.parent
    order = page.order
    lines = PaperOutline.lines(of: page.blocks)
    baseVersion = page.version
    self.library = library
  }

  /// Whether there are edits not saved yet.
  var isDirty: Bool { revision != savedRevision }
  var canUndo: Bool { !undoStack.isEmpty }
  var canRedo: Bool { !redoStack.isEmpty }

  /// A new block id.
  func newBlockID() -> String { minter.id() }

  // MARK: Changes

  /// Records the state before a change for undo, then counts the change.
  ///
  /// - Parameter typingIn: The block whose text the change types into;
  ///   typing on in the same block joins the previous undo step.
  func change(typingIn lineID: String? = nil, _ body: () -> Void) {
    if lineID == nil || lineID != typingLineID {
      undoStack.append(snapshot)
      if undoStack.count > 500 { undoStack.removeFirst() }
      redoStack = []
    }
    typingLineID = lineID
    body()
    lines = PaperOutline.normalized(lines)
    revision += 1
  }

  private var snapshot: PaperDocumentSnapshot {
    PaperDocumentSnapshot(title: title, icon: icon, lines: lines, focusedLineID: focusedLineID)
  }

  func undo() {
    guard let previous = undoStack.popLast() else { return }
    redoStack.append(snapshot)
    restore(previous)
  }

  func redo() {
    guard let next = redoStack.popLast() else { return }
    undoStack.append(snapshot)
    restore(next)
  }

  private func restore(_ state: PaperDocumentSnapshot) {
    title = state.title
    icon = state.icon
    lines = state.lines
    typingLineID = nil
    revision += 1
    if let line = state.focusedLineID, lines.contains(where: { $0.id == line }) {
      focus(.line(line), caret: .end)
    }
  }

  /// Sets the title, as typed in the page's heading.
  func setTitle(_ newTitle: String) {
    guard newTitle != title else { return }
    change(typingIn: "title") { title = newTitle }
  }

  func setIcon(_ newIcon: String?) {
    guard newIcon != icon else { return }
    change { icon = newIcon }
  }

  /// Moves the page under `newParent` at `newOrder` with its next save.
  func setPlace(parent newParent: String?, order newOrder: Double) {
    guard newParent != parent || newOrder != order else { return }
    change {
      parent = newParent
      order = newOrder
    }
  }

  // MARK: Focus

  /// Asks the view of `target` to take the keyboard, with the cursor at `caret`.
  func focus(_ target: PaperFocusTarget, caret: PaperCaret) {
    focusTokens += 1
    focusRequest = PaperFocusRequest(target: target, caret: caret, token: focusTokens)
  }

  /// Puts the keyboard away from whichever block has it.
  func endEditing() {
    activeEditor?.endEditing()
    focusedLineID = nil
    slashQuery = nil
  }

  /// Updates the slash command for `lineID`'s shown text.
  func updateSlashQuery(lineID: String, plain: String) {
    guard let line = lines.first(where: { $0.id == lineID }), line.kind == .text, plain.hasPrefix("/") else {
      if slashQuery?.lineID == lineID { slashQuery = nil }
      return
    }
    let query = String(plain.dropFirst())
    slashQuery = query.contains(where: \.isWhitespace) || query.count > 24 ? nil : PaperSlashQuery(lineID: lineID, query: query)
  }

  /// Closes the slash command's menu, leaving what was typed.
  func dismissSlashQuery() { slashQuery = nil }

  // MARK: Stored changes

  /// Takes the page as stored now: shows a change made elsewhere at once
  /// when nothing here is unsaved, else keeps the edits and raises a
  /// ``conflict``. A save of this document arriving back is not a change.
  func receive(_ record: PageRecord?) {
    guard let record else {
      isDeleted = true
      return
    }
    isDeleted = false
    stored = record
    guard record.version > baseVersion else { return }
    if let from = savingFrom, record.version == from + 1 { return }
    if isDirty { conflict = record } else { adopt(record) }
  }

  /// Settles a ``conflict`` by saving the edits here over the stored page.
  func keepMine() {
    guard let conflict else { return }
    baseVersion = conflict.version
    self.conflict = nil
    revision += 1
  }

  /// Settles a ``conflict`` by dropping the unsaved edits.
  func showTheirs() {
    guard let conflict else { return }
    adopt(conflict)
  }

  private func adopt(_ record: PageRecord) {
    stored = record
    title = record.title
    icon = record.icon
    parent = record.parent
    order = record.order
    lines = PaperOutline.lines(of: record.blocks)
    baseVersion = record.version
    savedRevision = revision
    conflict = nil
    failure = nil
    typingLineID = nil
  }

  // MARK: Saving

  /// Saves the edits not saved yet, one save at a time, each on the
  /// version it was made on. A save already running saves what follows it.
  func save() async {
    guard savingFrom == nil else { return }
    while isDirty, conflict == nil, !isDeleted {
      let sent = revision
      let from = baseVersion
      let request = pageSave(expectedVersion: from)
      savingFrom = from
      do {
        try await connection.savePage(request)
        savingFrom = nil
        baseVersion = max(baseVersion, from + 1)
        savedRevision = sent
        failure = nil
      } catch is CancellationError {
        savingFrom = nil
        Self.logger.notice("saving a page stopped: cancelled", metadata: ["page": "\(pageID)"])
        return
      } catch {
        savingFrom = nil
        Self.logger.warning("saving a page failed", metadata: ["page": "\(pageID)", "error": "\(error)"])
        // A newer version stored elsewhere is why a versioned save is refused.
        if stored.version > baseVersion { conflict = stored } else { failure = "\(error)" }
        return
      }
    }
  }

  /// Saves once the edits have settled for half a second; a newer edit
  /// cancels the wait and starts its own (PAPER.md, A page).
  func saveAfterPause() async {
    guard isDirty else { return }
    do {
      try await Task.sleep(for: .milliseconds(500))
    } catch is CancellationError {
      Self.logger.trace("a newer edit took over the wait to save", metadata: ["page": "\(pageID)"])
      return
    } catch {
      Self.logger.warning("waiting to save failed; saving now", metadata: ["page": "\(pageID)", "error": "\(error)"])
    }
    await save()
  }

  /// The save for the page as it is here.
  private func pageSave(expectedVersion: Int64) -> PageSave {
    let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
    return PageSave(
      page: pageID, parent: parent, title: trimmed.isEmpty ? "Untitled" : trimmed, icon: icon,
      section: stored.section, blocks: PaperOutline.blocks(of: lines), order: order, project: stored.project,
      expectedVersion: expectedVersion, at: minter.now())
  }

  func dismissFailure() { failure = nil }
}

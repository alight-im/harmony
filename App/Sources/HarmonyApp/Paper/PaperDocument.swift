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
/// carries the version it was made on. A version stored elsewhere meanwhile
/// (an agent, another device) is merged into the edits here at once
/// (``PaperMerge``): each block keeps the side that changed it, this
/// device's change winning when both did, and the merge is saved. Nothing
/// asks the person to choose (PAPER.md, Saving and changes from elsewhere).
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
  /// The stored version the edits here are made on, and what it held.
  private var baseVersion: Int64
  private var base: PaperPageState
  /// The version a save in flight was made on, while one is.
  private var savingFrom: Int64?
  /// The last save's failure, with the real error.
  private(set) var failure: String?
  /// Whether the page was deleted while open.
  private(set) var isDeleted = false

  enum Shortcut { case insert, mention }
  var shortcut: Shortcut?
  @ObservationIgnored private var currentSave: Task<Void, Never>?

  /// Where the keyboard focus should go next; the target's view takes it.
  private(set) var focusRequest: PaperFocusRequest?
  /// A mounted editor handles this request directly, without a second scroll.
  @ObservationIgnored var mountedFocus: PaperFocusRequest?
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
    base = PaperPageState(page)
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

  /// The page as it is here.
  private var state: PaperPageState {
    PaperPageState(title: title, icon: icon, parent: parent, order: order, lines: lines)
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

  /// Retire the transfer only when its destination has the keyboard. A
  /// recycled row must never replay a completed transfer.
  func didFocus(_ target: PaperFocusTarget) {
    if focusRequest?.target == target { focusRequest = nil }
  }

  /// Puts the keyboard away from whichever block has it.
  func endEditing() {
    focusRequest = nil
    activeEditor?.endEditing()
    focusedLineID = nil
  }

  // MARK: Stored changes

  /// Takes the page as stored now: a change made elsewhere shows at once,
  /// merged into the edits here when there are unsaved ones. A save of
  /// this document arriving back is not a change.
  func receive(_ record: PageRecord?) {
    guard let record else {
      isDeleted = true
      return
    }
    guard record.owner == stored.owner, record.page == pageID, record.version >= stored.version else { return }
    isDeleted = false
    stored = record
    if record.version == baseVersion {
      // A confirmed snapshot can complete a locally cached page at the same version.
      guard PaperPageState(record) != base, savingFrom == nil else { return }
    } else if record.version < baseVersion { return }
    if let from = savingFrom, record.version == from + 1 { return }
    if isDirty { merge(record) } else { adopt(record) }
  }

  /// Rebases the unsaved edits here onto `record`, stored elsewhere, and
  /// counts the result as a change so it is saved.
  private func merge(_ record: PageRecord) {
    let theirs = PaperPageState(record)
    let merged = PaperMerge.merged(base: base, mine: state, theirs: theirs)
    Self.logger.info(
      "merged a page changed elsewhere", metadata: ["page": "\(pageID)", "version": "\(record.version)"])
    title = merged.title
    icon = merged.icon
    parent = merged.parent
    order = merged.order
    lines = merged.lines
    base = theirs
    baseVersion = record.version
    typingLineID = nil
    revision += 1
  }

  private func adopt(_ record: PageRecord) {
    stored = record
    title = record.title
    icon = record.icon
    parent = record.parent
    order = record.order
    lines = PaperOutline.lines(of: record.blocks)
    base = PaperPageState(record)
    baseVersion = record.version
    savedRevision = revision
    failure = nil
    typingLineID = nil
  }

  // MARK: Saving

  /// Saves the edits not saved yet, one save at a time, each on the
  /// version it was made on. A save already running saves what follows it.
  /// A save refused because the page changed elsewhere first merges that
  /// version and saves again.
  func save() async {
    if let currentSave {
      await currentSave.value
      return
    }
    guard isDirty else { return }
    // A view's debounce task may be cancelled by the next keystroke. A write
    // already sent must finish and establish the base for subsequent edits.
    let task = Task { await self.flush() }
    currentSave = task
    await task.value
    currentSave = nil
    if isDirty, !isDeleted, failure == nil { await save() }
  }

  private func flush() async {
    var merges = 0
    while isDirty, !isDeleted {
      let sent = revision
      let sentState = state
      let from = baseVersion
      let request = pageSave(sentState, expectedVersion: from)
      savingFrom = from
      do {
        let confirmed = try await connection.writePage(request)
        savingFrom = nil
        if baseVersion == from {
          baseVersion = confirmed.version
          base = PaperPageState(confirmed)
          stored = confirmed
        }
        savedRevision = sent
        failure = nil
      } catch is CancellationError {
        savingFrom = nil
        Self.logger.notice("saving a page stopped: cancelled", metadata: ["page": "\(pageID)"])
        return
      } catch {
        savingFrom = nil
        Self.logger.warning("saving a page failed", metadata: ["page": "\(pageID)", "error": "\(error)"])
        // A newer version stored elsewhere is why a versioned save is
        // refused: merge it (unless that happened while saving) and save again.
        if stored.version > baseVersion { merge(stored) }
        if baseVersion > from, merges < Self.mergesPerSave {
          merges += 1
          continue
        }
        failure = explain(error)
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

  /// How many times one save merges a newer version and tries again before
  /// it reports the refusal.
  private static let mergesPerSave = 3

  /// The save for `state` on `expectedVersion`.
  private func pageSave(_ state: PaperPageState, expectedVersion: Int64) -> PageSave {
    let trimmed = state.title.trimmingCharacters(in: .whitespacesAndNewlines)
    return PageSave(
      page: pageID, parent: state.parent, title: trimmed.isEmpty ? "Untitled" : trimmed, icon: state.icon,
      section: stored.section, blocks: PaperOutline.blocks(of: state.lines), order: state.order,
      project: stored.project, expectedVersion: expectedVersion, at: minter.now())
  }

  func dismissFailure() { failure = nil }
}

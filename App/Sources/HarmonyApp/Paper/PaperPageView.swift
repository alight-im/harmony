import Foundation
import HarmonyClient
import HarmonyCore
import AlightUIOutsiderUI
import SwiftUI

/// A page in Paper (PAPER.md, A page): waits for the page to sync, says so
/// when it was deleted, and otherwise edits it.
struct PaperPageView: View {
  let pageID: String
  let navigation: PaperNavigation
  let library: PaperLibrary
  let onAskAI: (PageRecord?) -> Void

  var body: some View {
    if let page = library.page(pageID) {
      PaperPageEditor(page: page, navigation: navigation, library: library, onAskAI: onAskAI)
        .id(pageID)
    } else if !library.isSynced {
      ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
    } else {
      ContentUnavailableView("Page Not Found", systemImage: "doc.questionmark", description: Text("It was deleted."))
    }
  }
}

/// The page editor, built around one ``PaperDocument``.
private struct PaperPageEditor: View {
  let navigation: PaperNavigation
  let library: PaperLibrary
  let onAskAI: (PageRecord?) -> Void
  @State private var document: PaperDocument
  @State private var menu: PaperBlockMenuRequest?
  @State private var action: PaperPageAction?
  @State private var linkURL = ""
  @State private var isAskingLink = false
  @State private var isMentioning = false
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.dismiss) private var dismiss

  init(page: PageRecord, navigation: PaperNavigation, library: PaperLibrary, onAskAI: @escaping (PageRecord?) -> Void) {
    self.navigation = navigation
    self.library = library
    self.onAskAI = onAskAI
    _document = State(initialValue: PaperDocument(page: page, library: library))
  }

  var body: some View {
    ScrollViewReader { proxy in
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 0) {
          PaperPageHeader(document: document, navigation: navigation) {
            action = PaperPageAction(kind: .icon, page: document.stored)
          }
          topDropZone
          blocks
          endArea
        }
        .padding(.horizontal, 20)
        .readableColumn()
      }
      .scrollDismissesKeyboard(.interactively)
      // The page's large heading is its title: the bar shows it only once
      // the heading has scrolled away, never twice (PAPER.md, A page).
      .scrollRevealedNavigationTitle(document.title.isEmpty ? "Untitled" : document.title, threshold: 80)
      .onChange(of: document.focusRequest) { _, request in
        guard case .line(let line)? = request?.target else { return }
        withAnimation(.snappy) { proxy.scrollTo(line, anchor: nil) }
      }
      .onAppear {
        guard let block = navigation.revealBlock else { return }
        navigation.revealBlock = nil
        proxy.scrollTo(block, anchor: .center)
      }
    }
    .safeAreaInset(edge: .bottom, spacing: 0) { bottomAccessory }
    .overlay { PaperPageStatusBanner(document: document) }
    .toolbar { toolbar }
    .paperPageActions($action, library: library, document: document) { deleted in
      navigation.forget(deleted)
    }
    .alert("Link", isPresented: $isAskingLink) {
      TextField("https://", text: $linkURL)
      Button("Cancel", role: .cancel) {}
      Button("Add") { addLink() }
    }
    .sheet(isPresented: $isMentioning) {
      PaperPagePicker(purpose: .mention, library: library) { page in
        guard let page else { return }
        document.activeEditor?.insertMention(title: page.title, page: page.page)
      }
    }
    .task(id: document.revision) { await document.saveAfterPause() }
    .onChange(of: library.page(document.pageID)) { _, record in document.receive(record) }
    .onChange(of: scenePhase) { _, phase in
      if phase != .active { Task { await document.save() } }
    }
    .onAppear { library.noteOpened(document.pageID) }
    .onDisappear { Task { await document.save() } }
  }

  // MARK: Blocks

  @ViewBuilder
  private var blocks: some View {
    let lines = document.lines
    let numbers = PaperOutline.numbers(of: lines)
    let visible = PaperOutline.visibleIndices(of: lines).map { (index: $0, line: lines[$0]) }
    ForEach(visible, id: \.line.id) { index, line in
      PaperBlockRow(
        line: line,
        number: numbers[line.id],
        isEmptyToggle: line.kind == .toggle && line.open != false
          && (index + 1 >= lines.count || lines[index + 1].depth <= line.depth),
        document: document,
        onOpenPage: { navigation.open($0) },
        onMenu: showMenu
      )
      .id(line.id)
    }
  }

  /// Where a block dropped above the first block lands.
  private var topDropZone: some View {
    Color.clear
      .frame(height: 6)
      .dropDestination(for: String.self) { items, _ in
        guard let id = items.compactMap(PaperDragItem.blockID(in:)).first else { return false }
        document.move(id, below: nil)
        return true
      }
  }

  /// The space below the last block: a tap there writes at the end.
  private var endArea: some View {
    Color.clear
      .frame(height: 160)
      .contentShape(Rectangle())
      .onTapGesture { document.focusEnd() }
      .accessibilityLabel("Add a block at the end")
      .accessibilityAddTraits(.isButton)
  }

  /// When the page was last changed, and by which App's plugin: a line at
  /// the end of the "…" menu, not on the page (PAPER.md, A page).
  private var lastEdited: Text {
    let stored = document.stored
    let edited = Date(timeIntervalSince1970: Double(stored.updated) / 1_000)
    let when = Text("Edited \(edited, format: .relative(presentation: .named))")
    guard let app = stored.changedBy else { return when }
    return Text("\(when) by \(app)")
  }

  // MARK: Bottom

  @ViewBuilder
  private var bottomAccessory: some View {
    VStack(spacing: 0) {
      if let menu {
        PaperBlockMenu(request: menu, document: document, onChoose: { choose($0, for: menu) }, onClose: closeMenu)
          .transition(.move(edge: .bottom).combined(with: .opacity))
      } else if document.isSelecting {
        PaperSelectionBar(document: document)
      } else if document.focusedLineID != nil {
        PaperKeyboardToolbar(
          document: document,
          onAskAI: askAI,
          onMenu: showMenu,
          onLink: {
            linkURL = ""
            isAskingLink = true
          },
          onMention: { isMentioning = true },
          onOpenPage: { navigation.open($0) },
          onHideKeyboard: endEditing)
      } else if navigation.isCompact, !document.isTitleFocused {
        PaperBottomBar(onAskAI: askAI, onNewPage: newPage)
      }
    }
    .animation(.snappy, value: menu)
  }

  private func showMenu(_ request: PaperBlockMenuRequest) {
    // While a block is edited the menu takes the keyboard's place, at its
    // size, as in Notion; the block keeps its cursor. A handle's menu
    // (its actions too) is the panel, with the keyboard away.
    if request.mode != .block, document.focusedLineID != nil, let editor = document.activeEditor {
      let inKeyboard = PaperBlockMenu(
        request: request, document: document,
        onChoose: { kind in
          _ = editor.showInPlaceOfKeyboard(nil)
          Task { await document.choose(kind, at: request.lineID, turning: request.mode != .insert) }
        },
        onClose: { _ = editor.showInPlaceOfKeyboard(nil) },
        fillsKeyboard: true)
      if editor.showInPlaceOfKeyboard(AnyView(inKeyboard)) { return }
    }
    document.endEditing()
    menu = request
  }

  private func closeMenu() {
    let line = menu?.lineID
    menu = nil
    if let line, document.lines.contains(where: { $0.id == line && $0.isTextual }) {
      document.focus(.line(line), caret: .end)
    }
  }

  private func choose(_ kind: PageBlockKind, for request: PaperBlockMenuRequest) {
    menu = nil
    Task { await document.choose(kind, at: request.lineID, turning: request.mode != .insert) }
  }

  // MARK: Toolbar

  @ToolbarContentBuilder
  private var toolbar: some ToolbarContent {
    // As in Notion: while typing, undo and redo, and no Done (the keyboard
    // toolbar puts the keyboard away); otherwise the favorite star and the
    // "…" menu (PAPER.md, A page).
    if isEditing {
      ToolbarItemGroup(placement: .primaryAction) {
        Button("Undo", systemImage: "arrow.uturn.backward", action: document.undo)
          .disabled(!document.canUndo)
          .keyboardShortcut("z", modifiers: .command)
        Button("Redo", systemImage: "arrow.uturn.forward", action: document.redo)
          .disabled(!document.canRedo)
          .keyboardShortcut("z", modifiers: [.command, .shift])
      }
    } else {
      ToolbarItemGroup(placement: .primaryAction) {
        Button(
          library.isFavorite(document.pageID) ? "Remove from Favorites" : "Add to Favorites",
          systemImage: library.isFavorite(document.pageID) ? "star.fill" : "star"
        ) { library.toggleFavorite(document.pageID) }
        Menu("More", systemImage: "ellipsis") { pageMenu }
      }
    }
  }

  /// Whether a block or the title has the keyboard.
  private var isEditing: Bool { document.focusedLineID != nil || document.isTitleFocused }

  /// Puts the keyboard away, from a block or the title.
  private func endEditing() {
    document.endEditing()
    document.isTitleFocused = false
  }

  @ViewBuilder
  private var pageMenu: some View {
    let page = document.stored
    Button("Add Page Inside", systemImage: "plus") {
      Task {
        guard let child = await document.addPageInside() else { return }
        navigation.expanded.insert(document.pageID)
        navigation.open(child)
      }
    }
    Divider()
    Button("Rename", systemImage: "pencil") {
      document.focus(.title, caret: .end)
    }
    Button("Change Icon", systemImage: "face.smiling") { action = PaperPageAction(kind: .icon, page: page) }
    Button("Move To…", systemImage: "arrow.right.doc.on.clipboard") {
      action = PaperPageAction(kind: .move, page: page)
    }
    Button("Duplicate", systemImage: "plus.square.on.square") {
      Task {
        await document.save()
        if let copy = await library.duplicate(library.page(page.page) ?? page) { navigation.open(copy) }
      }
    }
    Button(document.isSelecting ? "Done Selecting" : "Select Blocks", systemImage: "checkmark.circle") {
      document.endEditing()
      document.isSelecting.toggle()
    }
    Button("Copy as Markdown", systemImage: "doc.on.doc") {
      MessageClipboard.copy(document.markdown { library.page($0)?.title })
    }
    Button("Ask AI About This Page", systemImage: "sparkles", action: askAI)
    Divider()
    Button("Delete", systemImage: "trash", role: .destructive) { action = PaperPageAction(kind: .delete, page: page) }
    Divider()
    lastEdited
  }

  // MARK: Actions

  private func askAI() {
    Task {
      await document.save()
      onAskAI(library.page(document.pageID) ?? document.stored)
    }
  }

  private func newPage() {
    Task {
      guard let id = await library.createPage() else { return }
      navigation.open(id)
    }
  }

  private func addLink() {
    let url = linkURL.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !url.isEmpty else { return }
    document.activeEditor?.insertLink(url)
  }
}

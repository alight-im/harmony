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
        .id([page.owner, pageID])
    } else if let failure = library.model.failure {
      ContentUnavailableView("Couldn’t load the page", systemImage: "wifi.exclamationmark", description: Text(failure.localizedDescription))
    } else if !library.isSynced {
      ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
    } else {
      ContentUnavailableView("Page Not Found", systemImage: "doc.questionmark")
    }
  }
}

/// The page editor, built around one ``PaperDocument``.
private struct PaperPageEditor: View {
  let navigation: PaperNavigation
  let library: PaperLibrary
  let onAskAI: (PageRecord?) -> Void
  @State private var document: PaperDocument
  @State private var accessoryHeight: CGFloat = 0
  @State private var menu: PaperBlockMenuRequest?
  @State private var action: PaperPageAction?
  @State private var linkURL = ""
  @State private var isAskingLink = false
  @State private var isMentioning = false
  @Environment(SessionManager.self) private var session
  #if os(iOS)
    @State private var picker = PaperImport()
  #endif
  @Environment(\.scenePhase) private var scenePhase

  init(page: PageRecord, navigation: PaperNavigation, library: PaperLibrary, onAskAI: @escaping (PageRecord?) -> Void) {
    self.navigation = navigation
    self.library = library
    self.onAskAI = onAskAI
    _document = State(initialValue: navigation.document(for: page, library: library))
  }

  var body: some View {
    ScrollViewReader { proxy in
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 0) {
          PaperPageHeader(document: document, navigation: navigation) {
            action = PaperPageAction(kind: .icon, page: document.stored)
          }
          topDropZone
          #if os(iOS)
            if document.lines.allSatisfy({ $0.kind == .text && $0.text.isEmpty }) {
              Button { picker.begin(.image, document: document) } label: {
                Image(systemName: "photo.badge.plus")
                  .foregroundStyle(.secondary)
                  .frame(maxWidth: .infinity, minHeight: 116)
                  .alightSurface(.tinted(.primary.opacity(0.05)), in: RoundedRectangle(cornerRadius: 9))
                  .overlay { RoundedRectangle(cornerRadius: 9).stroke(.tertiary, style: StrokeStyle(dash: [4, 4])) }
              }
              .buttonStyle(.plain)
              .accessibilityLabel("Add an image")
              .padding(.bottom, 14)
            }
          #endif
          blocks
          endArea
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .readableColumn()
      }
      .contentMargins(.horizontal, 20, for: .scrollContent)
      .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
      .containerBackground(.clear, for: .navigation)
      .scrollDismissesKeyboard(.interactively)
      // The page's large heading is its title: the bar shows it only once
      // the heading has scrolled away, never twice (PAPER.md, A page).
      .scrollRevealedNavigationTitle(document.title.isEmpty ? "Untitled" : document.title, threshold: 80)
      .task(id: document.focusRequest) {
        guard let request = document.focusRequest, case .line(let line) = request.target,
              document.mountedFocus != request, !Task.isCancelled else { return }
        proxy.scrollTo(line, anchor: nil)
      }
      .onAppear {
        guard let block = navigation.revealBlock else { return }
        navigation.revealBlock = nil
        proxy.scrollTo(block, anchor: .center)
      }
    }
    #if os(iOS) && !targetEnvironment(macCatalyst)
      .safeAreaInset(edge: .bottom, spacing: 0) {
        Color.clear.frame(height: accessoryHeight).allowsHitTesting(false)
      }
      .overlay {
        EditorAccessory(content: bottomAccessory.onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
          accessoryHeight = $0
        })
        .ignoresSafeArea(.keyboard, edges: .bottom)
      }
    #else
      .safeAreaInset(edge: .bottom, spacing: 0) { bottomAccessory }
    #endif
    .overlay { PaperPageStatusBanner(document: document) }
    #if os(iOS)
      .modifier(PaperPickers(document: document, picker: picker))
    #endif
    .toolbar { toolbar }
    .onChange(of: document.shortcut) { _, value in
      guard let value else { return }
      document.shortcut = nil
      switch value {
      case .insert: showMenu(PaperBlockMenuRequest(lineID: document.focusedLineID, mode: .insert))
      case .mention: isMentioning = true
      }
    }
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
    .onChange(of: library.page(document.pageID), initial: true) { _, record in
      if library.isSynced || (record?.version ?? 0) > document.stored.version {
        document.receive(record)
      }
    }
    .onChange(of: library.isSynced) { _, synced in
      if synced { document.receive(library.page(document.pageID)) }
    }
    .onChange(of: scenePhase) { _, phase in
      if phase != .active { Task { await document.save() } }
    }
    .onAppear { library.noteOpened(document.pageID) }
    .onDisappear {
      endEditing()
      navigation.saveOnExit(document)
    }
  }

  // MARK: Blocks

  @ViewBuilder
  private var blocks: some View {
    let lines = document.lines
    let numbers = PaperOutline.numbers(of: lines)
    let visible = PaperOutline.visibleIndices(of: lines).map { (index: $0, line: lines[$0]) }
    ForEach(visible, id: \.line.id) { index, line in
      VStack(alignment: .leading, spacing: 0) {
        PaperBlockRow(
          line: line,
          number: numbers[line.id],
          isEmptyToggle: line.kind == .toggle && line.open != false
            && (index + 1 >= lines.count || lines[index + 1].depth <= line.depth),
          document: document,
          onOpenPage: { navigation.open($0) },
          onMenu: showMenu
        )
      }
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
      .overlay(alignment: .topLeading) {
        if document.lines.isEmpty {
          Text("Type / for commands or @ for mentions").foregroundStyle(.secondary)
        }
      }
      .contentShape(Rectangle())
      .onTapGesture { document.focusEnd() }
      .accessibilityLabel("Add a block at the end")
      .accessibilityAddTraits(.isButton)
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
      } else {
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
          onMedia: { action in
            #if os(iOS)
              picker.begin(action, document: document)
            #endif
          })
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
    ToolbarItem(placement: .primaryAction) {
      Menu {
        pageMenu
      } label: {
        if case .signedIn(let user) = session.state {
          SidebarProfileButton.picture(for: user)
            .frame(width: 32, height: 32)
            .clipShape(Circle())
        } else {
          Image(systemName: "person.crop.circle")
        }
      }
      .menuIndicator(.hidden)
      .buttonStyle(.plain)
      .frame(width: 44, height: 44)
      .glassCircle()
      .contentShape(Circle())
      .accessibilityLabel("Page options")
    }
    .sharedBackgroundVisibility(.hidden)
  }

  /// Puts the keyboard away, from a block or the title.
  private func endEditing() {
    document.endEditing()
    document.isTitleFocused = false
  }

  @ViewBuilder
  private var pageMenu: some View {
    let page = document.stored
    Button("Redo", systemImage: "arrow.uturn.forward", action: document.redo)
      .disabled(!document.canRedo)
      .keyboardShortcut("z", modifiers: [.command, .shift])
    Button(library.isFavorite(document.pageID) ? "Remove from Favorites" : "Add to Favorites",
           systemImage: library.isFavorite(document.pageID) ? "star.fill" : "star") {
      library.toggleFavorite(document.pageID)
    }
    Button("New Page", systemImage: "square.and.pencil", action: newPage)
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
      .tint(.red)
  }

  // MARK: Actions

  private func askAI() {
    endEditing()
    Task {
      await document.save()
      guard !document.isDirty else { return }
      onAskAI(document.stored)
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

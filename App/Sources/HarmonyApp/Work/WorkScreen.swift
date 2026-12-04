import HarmonyClient
import HarmonyCore
import AlightUIOutsiderUI
import SwiftUI

/// The Work page: every work conversation, newest first, with search. It is
/// the Work tab's root on touch devices; on the Mac it opens from the
/// sidebar like the other pages, with a toolbar button for a new one.
///
/// On touch devices the page's composer is the next Work chat's own docked
/// composer, resting where every chat's does. There is only ever that one:
/// focusing it fades the list away and brings the Work controls in above it
/// as it rises with the keyboard, and once the server takes the first
/// message the tab moves on to the new conversation.
///
/// The filter button at the top right narrows the list in the
/// manner of Photos (``WorkFilterMenu``); code review sessions list only
/// when its Reviews type is on (docs/REVIEW.md, Review sessions).
struct WorkScreen: View {
  @Environment(AppModel.self) private var app
  @State private var searchText = ""
  /// Whether the search field is active: the composer steps aside for it.
  @State private var isSearching = false
  @State private var presentedChat: PushedChat?
  /// The list's filters and view options; kept on the device.
  private var preferences = WorkListPreferences()
  /// The next Work chat, whose composer is the page's.
  @State private var nextChat: ConversationModel?
  @State private var dock = ComposerDockLink()
  /// Whether the person is writing the next Work chat: the list steps aside.
  @State private var composing = false

  private var newWorkChat: AlightPrimaryAction? {
    #if os(macOS)
      AlightPrimaryAction("New Work Chat", systemImage: "square.and.pencil") {
        presentedChat = PushedChat(conversation: app.minter.id(), isNew: true)
      }
    #else
      nil
    #endif
  }

  var body: some View {
    NavigationStack {
      List { rows }
      .warmConversationOrder(shown.map(\.conversation))
      .listStyle(.plain)
      .overlay { emptyState }
      #if os(iOS)
        // The last rows scroll clear of the composer.
        .contentMargins(.bottom, 96, for: .scrollContent)
        .scrollDisabled(composing)
        // The keyboard is the composer's to follow: the list and its search
        // field stay where they are under it.
        .ignoresSafeArea(.keyboard)
      #endif
      .navigationTitle("Work")
      #if os(iOS)
        .navigationBarTitleDisplayMode(.large)
      #endif
      .pageSidebarToolbar()
      .harmonyPageSearchable(text: $searchText, isPresented: $isSearching, prompt: "Search work conversations")
      .alightToolbar(primary: newWorkChat, isFiltered: preferences.filter.narrowsList, filterAndSort: {
        WorkFilterMenu(filter: preferences.binding, machines: machines, folders: folders)
          .equatable()
      })
      .navigationDestination(item: $presentedChat) { chat in
        PushedChatDestination(chat: chat)
      }
    }
    #if os(iOS)
      // While composing the page is the new chat's: the page background
      // covers the whole page, bar included, leaving the composer and its
      // Work controls. Nothing under it changes (hiding the bar would slide
      // the page up), so the list comes back exactly as it was.
      .overlay {
        if presentedChat == nil {
          WorkKeyboardFade(dock: dock, cover: composing)
            .ignoresSafeArea()
            .allowsHitTesting(composing)
        }
      }
      // The list's composer, over the page and the cover; a chat opened from
      // the list brings its own.
      .overlay {
        if presentedChat == nil, !isSearching {
          composer
            // Leaves and comes back at once: the search field's own
            // animation must not fade it.
            .transition(.identity)
        }
      }
      .ignoresSafeArea(.keyboard)
    #endif
    .onAppear(perform: prepareNextChat)
    // A Work conversation picked elsewhere (the sidebar, search) opens on
    // this stack, over the list.
    .onChange(of: app.workOpenRequest, initial: true) {
      guard let request = app.takeWorkOpenRequest() else { return }
      presentedChat = PushedChat(conversation: request.conversation, project: request.project)
    }
    // Back on the list after a new chat became real: a fresh next chat.
    .onChange(of: presentedChat) { _, chat in
      #if os(iOS) && DEBUG
        // Times the push and the pop, to find what stalls them.
        FrameTimingLog.shared.begin(chat == nil ? "work back" : "work push")
      #endif
      if chat == nil, nextChat?.conversation != nil { nextChat = nil; prepareNextChat() }
    }
    .task(id: nextChat?.id) { await nextChat?.run() }
    .onChange(of: app.newConversationFolder, initial: true) { _, folder in nextChat?.newFolder = folder }
    .onChange(of: app.workDevice, initial: true) { _, device in nextChat?.newDevice = device }
  }

  /// The next Work chat's composer, the page's only one.
  @ViewBuilder private var composer: some View {
    #if os(iOS)
      if let nextChat {
        DockedComposer(
          model: nextChat, dock: dock, workControlsWhileComposing: true,
          focusRequests: app.workComposeRequests,
          onAccepted: { openSent(nextChat) },
          onComposingChange: { value in composing = value }
        )
      }
    #endif
  }

  /// A next Work chat to write, made once per page.
  private func prepareNextChat() {
    guard nextChat == nil else { return }
    let model = ConversationModel(id: app.minter.id(), connection: app.connection, files: app.files, minter: app.minter)
    model.newKind = .work
    model.newFolder = app.newConversationFolder
    model.newDevice = app.workDevice
    nextChat = model
  }

  /// The server took the first message: the new conversation opens on this
  /// stack over the list, so its back button returns to Work.
  private func openSent(_ next: ConversationModel) {
    presentedChat = PushedChat(conversation: next.id)
  }

  /// The conversations the filter and search leave, in its groups: pinned
  /// and recent (and settled when shown), or by machine or folder.
  @ViewBuilder private var rows: some View {
    ForEach(groups, id: \.title) { group in
      if groups.count > 1 { groupLabel(group.title) }
      ForEach(group.conversations) { row($0) }
    }
  }

  /// One labelled group of rows.
  private struct RowGroup {
    var title: String
    var conversations: [ConversationRecord]
  }

  private var filter: WorkListFilter { preferences.filter }

  /// Every Work conversation, whatever the filter.
  private var work: [ConversationRecord] {
    app.list.conversations.filter { $0.kind == .work }
  }

  /// What the filter and search leave, in the filter's order.
  private var shown: [ConversationRecord] {
    let query = SearchQuery(searchText)
    return filter.sorted(work.filter { filter.includes($0) && (query.isEmpty || query.matches($0.title)) })
  }

  private var groups: [RowGroup] {
    let shown = shown
    switch filter.grouping {
    case .none:
      let active = shown.filter { $0.archived == nil }
      let pinned = active.filter { $0.pinned != nil }
      let archived = shown.filter { $0.archived != nil }
      return [
        RowGroup(title: "Pinned", conversations: pinned),
        RowGroup(title: "Recent", conversations: active.filter { $0.pinned == nil }),
        RowGroup(title: "Settled", conversations: archived),
      ].filter { !$0.conversations.isEmpty }
    case .machine:
      return grouped(shown) { machineName(WorkListFilter.machine(of: $0)) }
    case .folder:
      return grouped(shown) { folderName(WorkListFilter.folder(of: $0)) }
    }
  }

  /// `conversations` in groups titled by `title`, in order of first appearance.
  private func grouped(
    _ conversations: [ConversationRecord], by title: (ConversationRecord) -> String
  ) -> [RowGroup] {
    var groups: [RowGroup] = []
    for conversation in conversations {
      let name = title(conversation)
      if let index = groups.firstIndex(where: { $0.title == name }) {
        groups[index].conversations.append(conversation)
      } else {
        groups.append(RowGroup(title: name, conversations: [conversation]))
      }
    }
    return groups
  }

  /// Every computer, for the Machines menu.
  private var machines: [WorkFilterMenu.Machine] {
    app.tunnelDevices.devices.map { WorkFilterMenu.Machine(id: $0.device, name: $0.name) }.sorted { $0.name < $1.name }
  }

  /// Every folder a Work conversation works in, for the Folders menu.
  private var folders: [String] {
    Set(work.map(WorkListFilter.folder(of:))).sorted { folderName($0) < folderName($1) }
  }

  private func machineName(_ machine: String) -> String {
    machine == WorkListFilter.cloudMachine
      ? "Cloud" : app.tunnelDevices.device(machine)?.name ?? "Removed Computer"
  }

  private func folderName(_ folder: String) -> String {
    folder.isEmpty ? "No Folder" : (folder as NSString).lastPathComponent
  }

  @ViewBuilder
  private var emptyState: some View {
    if !app.list.isSynced && app.list.conversations.isEmpty {
      ProgressView().accessibilityLabel("Loading conversations")
    } else if work.isEmpty {
      EmptyPageSymbol(label: "No Work Conversations", systemImage: "hammer")
    } else if shown.isEmpty, !searchText.isEmpty {
      ContentUnavailableView.search(text: searchText)
    } else if shown.isEmpty {
      ContentUnavailableView(
        "No Matches", systemImage: "line.3.horizontal.decrease")
    }
  }

  /// A group's label, styled as a list section header.
  private func groupLabel(_ title: String) -> some View {
    Text(title)
      .font(.subheadline.weight(.semibold))
      .foregroundStyle(.secondary)
      .listRowSeparator(.hidden)
      .padding(.top, 8)
  }

  private func row(_ conversation: ConversationRecord) -> some View {
    WorkConversationRow(
      conversation: conversation, machine: machineName(WorkListFilter.machine(of: conversation)),
      isCompact: filter.compactRows
    )
    .rowAction { presentedChat = PushedChat(conversation: conversation.conversation, project: conversation.project) }
    .warmsConversation(conversation.conversation)
    // Swipe from the right to settle: a finished conversation leaves the
    // list (it is the synced `archived` state, shown as Settled in Work).
    // A full swipe settles; settled ones, when shown, swipe to unsettle.
    // Trailing, so it never competes with the sidebar's swipe from the left.
    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
      let settled = conversation.archived != nil
      Button(
        settled ? "Unsettle" : "Settle",
        systemImage: settled ? "arrow.uturn.backward.circle" : "checkmark.circle"
      ) {
        Task { await app.list.setArchived(!settled, conversation) }
      }
      .tint(settled ? .gray : .green)
    }
  }
}

/// A conversation pushed onto a tab's navigation stack.
struct PushedChat: Hashable {
  var conversation: String
  /// The project a new conversation is made in, or nil.
  var project: String? = nil
  /// Whether the conversation was just minted for a new chat.
  var isNew = false
}

/// A conversation pushed onto a page's stack: the chat screen under a
/// transparent navigation bar that keeps only the back button.
private struct PushedChatDestination: View {
  var chat: PushedChat

  var body: some View {
    ChatScreen(conversation: chat.conversation, project: chat.project, isNew: chat.isNew)
      #if os(iOS) && DEBUG
        .onAppear { FrameTimingLog.shared.mark("chat appeared") }
        .onDisappear { FrameTimingLog.shared.mark("chat gone") }
      #endif
      #if os(iOS)
        .toolbar(.visible, for: .navigationBar)
        .toolbarBackground(.hidden, for: .navigationBar)
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
      #endif
  }
}

#if os(iOS)
  /// Use the same end frame, animation curve and duration as the dock.
  private struct WorkKeyboardFade: UIViewRepresentable {
    let dock: ComposerDockLink
    let cover: Bool

    func makeUIView(context: Context) -> Cover {
      let view = Cover()
      view.backgroundColor = UIColor(Color.alightPage)
      view.alpha = 0
      dock.onKeyboardFrame = { [weak view] frame, duration, curve in
        view?.move(to: frame, duration: duration, curve: curve)
      }
      return view
    }

    func updateUIView(_ view: Cover, context: Context) {
      guard view.composing != cover else { return }
      view.composing = cover
      view.followFocus()
    }

    final class Cover: UIView {
      var composing = false
      private var maximumLift: CGFloat = 0
      private var progress: CGFloat = 0
      private var animation: (TimeInterval, UInt)?
      private var focusTask: Task<Void, Never>?

      func move(to frame: CGRect?, duration: TimeInterval, curve: UInt) {
        guard let window, let frame else { return }
        let end = window.convert(frame, from: window.screen.coordinateSpace)
        let lift = max(0, window.bounds.maxY - end.minY - window.safeAreaInsets.bottom)
        maximumLift = max(lift, maximumLift)
        progress = maximumLift > 0 ? min(1, lift / maximumLift) : 0
        animation = (duration, curve)
        if composing || alpha > 0 {
          focusTask?.cancel()
          fade(to: progress)
        }
        if lift == 0 { maximumLift = 0 }
      }

      func followFocus() {
        focusTask?.cancel()
        focusTask = Task { [weak self] in
          // Allow a will-change-frame notification from this focus cycle
          // to take over. Hardware keyboards have no on-screen frame.
          await Task.yield()
          guard !Task.isCancelled, let self else { return }
          fade(to: composing ? 1 : 0)
        }
      }

      private func fade(to value: CGFloat) {
        let (duration, curve) = animation ?? (0.25, 0)
        UIView.animate(withDuration: duration, delay: 0,
          options: UIView.AnimationOptions(rawValue: curve << 16).union([.beginFromCurrentState, .allowUserInteraction])) {
          self.alpha = value
        }
      }
    }
  }
#endif

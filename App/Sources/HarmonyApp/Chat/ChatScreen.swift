import HarmonyClient
import HarmonyCore
import AlightUIOutsiderUI
import SwiftUI

/// A conversation: its messages, the composer and the new-chat greeting.
///
/// A conversation that does not exist yet shows the greeting and becomes real
/// with its first message. The screen runs the conversation's subscriptions
/// while it is on screen.
struct ChatScreen: View {
  let conversation: String
  /// The project a new conversation is made in, or nil.
  var project: String? = nil
  /// Whether `conversation` was just minted here for a new chat, so it gets
  /// the greeting; any other id is an existing conversation, which shows
  /// the loading screen until it has synced.
  var isNew = false
  /// The kind a new conversation here is made as, whatever the app's new-chat
  /// kind is; nil follows it. A tab's new-chat screen stays loaded while
  /// another tab shows, so the Chat tab's must not turn Work behind it.
  var pinnedKind: ConversationKind? = nil
  @Environment(AppModel.self) private var app

  var body: some View {
    ChatContent(conversation: conversation, project: project, isNew: isNew, pinnedKind: pinnedKind, app: app)
      // A different conversation gets fresh state: model, scroll and drafts.
      .id(conversation)
  }
}

/// The conversation screen's content, built around one ``ConversationModel``.
private struct ChatContent: View {
  @State private var model: ConversationModel
  @State private var bot: ThreadControls?
  @State private var editing: ChatMessage?
  @State private var action: ChatAction?
  @State private var artifact: ArtifactView?
  @State private var flight = SendFlight()
  @State private var dock = ComposerDockLink()
  /// Paper in this chat's sheet, while an agent here used the pages.
  @State private var paper = PaperChatSession()
  @State private var scrollTrigger = 0
  /// The one-shot focus request a freshly opened new chat sends its composer.
  @State private var initialComposerFocus = 0
  /// Whether that first focus request has already been made for this visit.
  @State private var focusedNewComposer = false
  /// The navigation bar's bottom edge from the top of the screen, as laid
  /// out by the system.
  @State private var barBottom: CGFloat = 0
  @Environment(DeviceSettings.self) private var settings
  @Environment(\.openSidebar) private var openSidebar
  /// True while the chat is pushed onto a page's stack, where the back
  /// button already covers leaving and a sidebar button would be redundant.
  @Environment(\.isPresented) private var isPushed
  @Environment(AppModel.self) private var app
  private let isNew: Bool
  private let pinnedKind: ConversationKind?

  init(conversation: String, project: String?, isNew: Bool, pinnedKind: ConversationKind?, app: AppModel) {
    self.isNew = isNew
    self.pinnedKind = pinnedKind
    if let id = BotRecord.id(forConversation: conversation) {
      _bot = State(initialValue: ThreadControls(id: id))
    }
    _model = State(
      initialValue: ConversationModel(
        id: conversation, project: project, connection: app.connection, files: app.files, minter: app.minter))
  }

  var body: some View {
    ZStack {
      content
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    // The list runs under the navigation bar; its own top inset keeps the
    // first message clear of it, and the bar's soft edge forms over it.
    .ignoresSafeArea(.container, edges: .top)
    #if os(macOS) || targetEnvironment(macCatalyst)
      .safeAreaInset(edge: .bottom, spacing: 0) { composer }
    #endif
    // A system toolbar, so the system draws the buttons' glass and the
    // scroll edge under them.
    .toolbar {
      if Platform.isTouchDevice, model.project == nil, !isPushed, bot?.isProfile != false, bot?.reply == nil {
        ToolbarItem(placement: .sidebarButton) {
          Button { openSidebar() } label: { SidebarGlyph().reportsToolbarButtonRow() }
            .accessibilityLabel("Open sidebar")
        }
      }
      // Picks only the next conversation; global Work mode has no choice.
      if bot == nil, model.project == nil, model.conversation == nil, app.mode == .chat, !Platform.isTouchDevice {
        ToolbarItem(placement: .principal) { NewChatKindMenu() }
      }
      // Bash mode is a Work control (docs/BASH_MODE.md), in the … menu.
      let offersBashMode = app.account?.allows(.hostMachine) == true && knownConversation?.kind == .work
      if let bot {
        ThreadToolbar(bot: bot)
      } else if let conversation = knownConversation, conversation.temporary == nil {
        ToolbarItemGroup(placement: .primaryAction) {
          Button {
            app.mode = .chat
            app.startNewConversation()
          } label: {
            // A pushed chat has no sidebar button: this one reports the
            // bar's row for toasts instead.
            Label("New chat", systemImage: "square.and.pencil").reportsToolbarButtonRow()
          }
          if let paperActivity {
            PaperChatButton(activity: paperActivity, isPresented: $paper.isPresented)
          }
          ChatOptionsMenu(
            conversation: conversation, bashMode: offersBashMode ? model : nil,
            tasks: conversation.kind == .work ? model.messages : nil)
        }
      } else if !isNew {
        // An existing conversation not loaded yet: its buttons from the
        // start, options waiting for its row, so none snaps in later.
        ToolbarItemGroup(placement: .primaryAction) {
          Button {
            app.mode = .chat
            app.startNewConversation()
          } label: {
            Label("New chat", systemImage: "square.and.pencil").reportsToolbarButtonRow()
          }
          Button {} label: { Label("Chat options", systemImage: "ellipsis") }
            .disabled(true)
        }
      } else if model.project == nil {
        ToolbarItem(placement: .primaryAction) { TemporaryChatButton(model: model) }
      }
    }
    #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
    #endif
    .alightSurface(.page)
    // The bar's height as the system lays it out, for the list running
    // under it.
    .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.top } action: { barBottom = $0 }
    #if os(iOS) && !targetEnvironment(macCatalyst)
      .overlay { composer }
      .ignoresSafeArea(.keyboard)
    #endif
    .overlay {
      if isLoading { ChatLoadingView() }
    }
    .overlay(alignment: .topLeading) {
      SendFlightOverlay(flight: flight)
    }
    .environment(flight)
    #if os(iOS)
      .fullScreenCover(item: $editing) { message in editSheet(message) }
      .fullScreenCover(item: $artifact) { ArtifactViewerView(artifact: $0) }
    #else
      .sheet(item: $editing) { message in editSheet(message).frame(minWidth: 520, minHeight: 420) }
      .sheet(item: $artifact) { ArtifactViewerView(artifact: $0).frame(minWidth: 640, minHeight: 480) }
    #endif
    .modifier(ThreadPresentation(controls: bot, model: model))
    .onChange(of: app.newChatKind, initial: true) { _, kind in
      if let bot { model.newKind = bot.isProfile ? .chat : .work }
      else { model.newKind = pinnedKind ?? kind }
    }
    // Every new conversation is made with its computer and folder
    // (docs/DATA.md, Where a conversation works).
    .onChange(of: app.newConversationFolder, initial: true) { _, folder in
      if bot == nil { model.newFolder = folder }
    }
    .onChange(of: app.workDevice, initial: true) { _, device in
      if bot == nil { model.newDevice = device }
    }
    .onChange(of: app.newTemporary, initial: true) { _, temporary in
      if bot == nil { model.newTemporary = temporary }
    }
    .onChange(of: model.conversation) { _, record in
      guard bot == nil else { return }
      if let record, record.temporary != nil {
        app.temporaryConversation = record
      } else if app.temporaryConversation?.conversation == record?.conversation {
        // Saved: it lists with every other conversation now.
        app.temporaryConversation = nil
      }
    }
    // Starting a chat opens its composer, not a dead field the person has
    // to find and tap first. The chat screen can already exist inside
    // the tab bar while another tab is selected, so wait until it is the
    // selected surface and give its dock one beat to connect the editor.
    .task(id: app.selectedTab) {
      guard Platform.isTouchDevice, isNew, app.selectedTab == .home, !focusedNewComposer else { return }
      focusedNewComposer = true
      if await Task.sleepUnlessCancelled(for: .milliseconds(180)) {
        initialComposerFocus += 1
      }
    }
    .task { await model.run() }
    .task(id: action?.id) { await action?.perform(on: model) }
    // PAPER.md, Paper in chats: the pages are only read once an agent used them.
    .onChange(of: needsPages, initial: true) { _, needed in
      if needed { app.paper.prepare() }
    }
    .onChange(of: paperActivity) { _, activity in
      if let activity { paper.follow(activity, library: app.paper) }
    }
    .onChange(of: paper.isPresented) { _, presented in
      if presented, let paperActivity { paper.follow(paperActivity, library: app.paper) }
    }
    .sheet(isPresented: $paper.isPresented) {
      PaperScreen(navigation: paper.navigation, isInSheet: true)
        .presentationDetents([.medium, .large])
        #if os(iOS)
          .presentationBackground(.regularMaterial)
        #endif
        #if os(macOS)
          .frame(minWidth: 560, minHeight: 640)
        #endif
    }
    .environment(\.openPaperPage, openPaperPage)
  }

  /// Whether the chat shows pages: an agent here used them, or a message
  /// attaches one (its card shows the page).
  private var needsPages: Bool {
    paperActivity != nil || model.messages.contains { $0.attachments.contains { $0.paperPage != nil } }
  }

  /// Opens a page card's page in this chat's Paper sheet (PAPER.md, Pages
  /// in chats).
  private var openPaperPage: OpenPaperPageAction {
    OpenPaperPageAction { page in
      // Settle where the agent was first, so opening the sheet keeps this page.
      if let paperActivity { paper.follow(paperActivity, library: app.paper) }
      paper.navigation.show(page, ancestors: app.paper.ancestors(of: page).map(\.page))
      paper.isPresented = true
    }
  }

  /// Whether an agent in this conversation used the pages, and where.
  private var paperActivity: PaperChatActivity? {
    PaperChatActivity.of(model.messages, pages: Set(app.paper.pages.map(\.page)))
  }

  /// The conversation's row: the model's once it has loaded, the synced
  /// list's before that, so the toolbar is laid out for it from the start.
  private var knownConversation: ConversationRecord? {
    model.conversation ?? (isNew ? nil : app.list.conversations.first { $0.conversation == model.id })
  }

  private var composer: some View {
    // Work's controls show on the home page only while the composer is up,
    // as on Work's (docs/DATA.md, Where a conversation works).
    DockedComposer(
      model: model, dock: dock, workControlsWhileComposing: true,
      focusRequests: initialComposerFocus, onSend: { scrollTrigger += 1 },
      onAccepted: { bot?.reply = nil },
      placeholder: bot.map { $0.reply == nil ? "Message \($0.name)" : "Reply" },
      bot: bot)
      .environment(flight)
  }

  private func editSheet(_ message: ChatMessage) -> some View {
    EditMessageSheet(model: model, original: message) { text in
      action = ChatAction(kind: .edit(message, text: text))
      scrollTrigger += 1
    }
  }

  @ViewBuilder
  private var content: some View {
    if model.messages.isEmpty {
      // A fresh assistant chat gets the centered welcome. Temporary chats
      // replace it with their privacy controls; Work leaves no room either
      // way (its bar sits over the composer).
      if let bot, bot.isProfile {
        ChatGreetingArea(dock: dock) { NewChatGreeting() }
      } else if isNew, model.conversation == nil, model.project == nil, model.newKind != .work {
        ChatGreetingArea(dock: dock) {
          if app.newTemporary != nil {
            TemporaryChatGreeting()
          } else {
            NewChatGreeting()
          }
        }
      }
    } else {
      MessageListView(
        messages: model.shownMessages,
        messageDensity: settings.messageDensity,
        isBusy: model.isReplying,
        onEdit: { editing = $0 },
        onRetry: { action = ChatAction(kind: .retry($0)) },
        onSelectVersion: { version in action = ChatAction(kind: .show(version: version)) },
        onOpenArtifact: { artifact = $0 },
        scrollTrigger: scrollTrigger,
        dock: dock,
        topInset: barBottom,
        workSwitch: WorkSwitchMarker.make(for: model.conversation, devices: app.tunnelDevices),
        conversation: bot == nil ? model.conversation?.conversation : nil,
        bot: bot, isSynced: model.isSynced
      )
    }
  }

  /// An existing conversation with nothing to show yet: the loading page
  /// covers the screen until it has synced.
  private var isLoading: Bool {
    if bot != nil { return model.messages.isEmpty && !model.isSynced && model.failure == nil && bot?.failure == nil }
    return !isNew && model.messages.isEmpty && (!model.isSynced || model.conversation == nil)
  }
}

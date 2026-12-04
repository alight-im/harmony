import AlightUIOutsiderUI
import Foundation
import HarmonyClient
import HarmonyCore
import SwiftUI

/// The conversation's messages in a scroll view that stays at the bottom while
/// a reply grows, unless the person has scrolled away.
///
/// On iOS the list scrolls in UIKit (see ``MessageListScrollDriver``), which
/// holds the offset steady while the keyboard and the composer move.
struct MessageListView: View {
  var messages: [ChatMessage]
  var messageDensity: MessageDensity
  /// Whether another reply is in progress, which turns retry off.
  var isBusy = false
  /// A note under the last message, like a failure.
  var notice: String?
  var onDismissNotice: () -> Void = {}
  var onEdit: (ChatMessage) -> Void
  var onRetry: (ChatMessage) -> Void
  var onSelectVersion: (String) -> Void
  var onOpenArtifact: (ArtifactView) -> Void = { _ in }
  /// Counts sends; each one pins the new turn to the top.
  var scrollTrigger = 0
  /// Where the composer sits, reported from UIKit as the keyboard moves it.
  var dock: ComposerDockLink?
  /// Room kept above the first message, when the list runs under something.
  var topInset: CGFloat = 0
  /// Where the chat switched to Work, shown under the message it follows;
  /// nil for a conversation that did not switch.
  var workSwitch: WorkSwitchMarker?
  /// The conversation shown, whose running tasks the transcript ends with
  /// (``RunningTasksLink``).
  var conversation: String?
  var bot: ThreadControls?
  var isSynced = false
  @Environment(AppModel.self) private var app
  @Environment(DeviceSettings.self) private var settings
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Namespace private var replySpace
  @State private var composerTop: CGFloat?
  @State private var readingInset: CGFloat?
  @State private var followsBottom = true
  @GestureState private var timeOffset: CGFloat = 0

  static let bottomID = "message-list-bottom"

  @State private var scrollDriver = MessageListScrollDriver()
  @Environment(\.showBanner) private var showBanner
  @Environment(SendFlight.self) private var flight: SendFlight?
  @State private var didInitialScroll = false
  @State private var tailTop: CGFloat = 0
  @State private var sendScrollUntil = Date.distantPast
  /// How many of the newest messages the list lays out. Every row is laid
  /// out at once, so opening a long conversation builds only its tail; the
  /// list takes earlier ones a page at a time as it nears its top.
  @State private var windowSize = Self.firstWindow

  private static let firstWindow = 12
  private static let windowPage = 24

  /// The messages laid out: the newest `windowSize` on iOS, where the
  /// driver keeps what shows still while earlier ones are added above.
  private var shown: ArraySlice<ChatMessage> {
    #if os(iOS)
      messages.suffix(windowSize)
    #else
      messages[...]
    #endif
  }

  nonisolated private static let space = "message-list"

  private var lastUserID: String? {
    messages.last(where: { $0.role == .user })?.id
  }

  /// The turn still generating: its messages get no controls until it stops.
  private var liveIDs: Set<String> {
    // Messages waiting for the reply's next step show after it (Steering).
    var turns = messages.reversed().lazy.filter { $0.id != ConversationModel.waitingMessagesID }.makeIterator()
    guard let last = turns.next(), last.isStreaming else { return [] }
    guard last.role == .assistant, let previous = turns.next(), previous.role == .user else { return [last.id] }
    return [last.id, previous.id]
  }

  private func bubble(_ message: ChatMessage, focused: Bool = false,
                      onReply: (() -> Void)? = nil, showOriginal: ((String) -> Void)? = nil) -> some View {
    MessageBubbleView(
      message: message,
      messageDensity: messageDensity,
      showsControls: !focused && !liveIDs.contains(message.id),
      isBusy: isBusy,
      onEdit: { onEdit(message) },
      onRetry: { onRetry(message) },
      onSelectVersion: onSelectVersion,
      onOpenArtifact: onOpenArtifact,
      isPrivateThread: bot != nil, focused: focused, onReply: onReply, showOriginal: showOriginal,
      onBotAction: bot.map { bot in { action in Self.perform(action, in: bot) } }
    )
  }

  /// Opens the sheet a Bot action card stands for.
  private static func perform(_ action: BotAction, in bot: ThreadControls) {
    switch action {
    case .customize: bot.edit()
    case .tasks: bot.showsTasks = true
    }
  }

  private func row(_ message: ChatMessage) -> some View {
    bubble(message)
    .id(message.rowIdentity)
    .onGeometryChange(for: CGFloat.self) {
      $0.frame(in: .named(Self.space)).minY
    } action: { top in
      #if os(iOS)
        scrollDriver.rowLaidOut(message.id, top: top)
      #endif
      if message.id == lastUserID { tailTop = top }
    }
  }

  var body: some View {
    if let bot {
      replyList(bot)
    } else {
      standardList
    }
  }

  private var standardList: some View {
    ScrollViewReader { proxy in
      scroller
        .overlay(alignment: .bottom) {
          ScrollButtonLayer(driver: scrollDriver)
        }
        .onAppear {
          #if os(macOS)
            scrollDriver.proxy = proxy
          #else
            let driver = scrollDriver
            flight?.toWindow = { _, rect in driver.windowRect(rect) }
            dock?.onMove = { [weak driver] top in driver?.composerMoved(to: top) }
            // The driver asks only while `hasEarlier` holds.
            let window = $windowSize
            driver.onReachTop = { window.wrappedValue += Self.windowPage }
          #endif
          scrollDriver.scrollToBottom(intent: .initial)
          if !messages.isEmpty { didInitialScroll = true }
        }
        .onChange(of: messages.count) { _, newCount in
          flight?.claim(messages)
          if newCount == 0 {
            // Conversation switched or cleared: re-arm the instant first
            // scroll so the next populate jumps (never animates) to the bottom.
            didInitialScroll = false
            scrollDriver.followsGrowth = true
            #if os(iOS)
              scrollDriver.pinnedTop = nil
            #endif
          } else if !didInitialScroll {
            // First time content populates for this conversation: jump to
            // the bottom instantly, once.
            scrollDriver.scrollToBottom(intent: .initial)
            didInitialScroll = true
          } else {
            scrollDriver.contentChanged(intent: .content)
          }
        }
        .onChange(of: streamingSignature) { _, _ in
          scrollDriver.contentChanged(intent: .streaming)
        }
        .onChange(of: scrollTrigger) { _, _ in
          beginPin()
        }
        .onChange(of: lastUserID) { old, new in
          guard old != nil, new != nil, didInitialScroll, messages.last?.isStreaming == true else { return }
          beginPin()
        }
        .onChange(of: tailTop) { _, top in
          // The last sent message always keeps room to reach the top; a new
          // row lays out a few frames after the send, so keep aiming.
          #if os(iOS)
            scrollDriver.pinnedTop = top
            if Date() < sendScrollUntil { pinSentMessage() }
          #endif
        }
        .onDisappear {
          scrollDriver.detach()
        }
    }
  }

  /// A native scroll view keeps the source and destination of a focused
  /// reply in one SwiftUI hierarchy. The conversation remains mounted and
  /// retains its reading position while the composer switches drafts.
  private func replyList(_ bot: ThreadControls) -> some View {
    GeometryReader { frame in
      #if os(iOS) && !targetEnvironment(macCatalyst)
        let bottom = composerTop.map { max(0, frame.frame(in: .global).maxY - $0) } ?? 112
      #else
        let bottom: CGFloat = 0
      #endif
      let top = max(topInset, frame.safeAreaInsets.top) + 10
      ScrollViewReader { proxy in
        ZStack(alignment: .bottom) {
          replyScroll(bot, proxy: proxy, top: top, bottom: readingInset ?? bottom)
            .blur(radius: bot.reply == nil ? 0 : 15)
            .allowsHitTesting(bot.reply == nil)
            .accessibilityHidden(bot.reply != nil)
          if let reply = bot.reply {
            Color.black.opacity(0.13)
              .contentShape(Rectangle())
              .onTapGesture { if !bot.sending { bot.reply = nil } }
              .accessibilityHidden(true)
              .transition(.opacity)
            focusedReply(reply)
              .padding(.top, top)
              .padding(.bottom, bottom + 12)
              .transition(.opacity)
          } else if !followsBottom {
            ScrollToBottomButton { proxy.scrollTo(Self.bottomID, anchor: .bottom) }
              .padding(.bottom, bottom + 8)
          }
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.32), value: bot.reply?.id)
        .onChange(of: bot.reply?.id) { _, selected in
          // Keep the original bubble in place as the keyboard comes up.
          readingInset = selected == nil ? nil : bottom
        }
        .onChange(of: messages.count) { _, _ in
          flight?.claim(messages)
          if bot.reply == nil, followsBottom || messages.last?.role == .user {
            proxy.scrollTo(Self.bottomID, anchor: .bottom)
          }
        }
        .onChange(of: streamingSignature) { _, _ in
          if bot.reply == nil, followsBottom { proxy.scrollTo(Self.bottomID, anchor: .bottom) }
        }
        .onChange(of: scrollTrigger) { _, _ in proxy.scrollTo(Self.bottomID, anchor: .bottom) }
      }
      #if os(iOS)
        .coordinateSpace(.named(SendFlight.contentSpaceName))
        .onAppear {
          let origin = frame.frame(in: .global).origin
          flight?.toWindow = { _, rect in rect.offsetBy(dx: origin.x, dy: origin.y) }
          let target = $composerTop
          dock?.onMove = { top in target.wrappedValue = top }
        }
      #endif
    }
    #if os(iOS)
      .ignoresSafeArea(.container, edges: .bottom)
    #endif
  }

  private func replyScroll(_ bot: ThreadControls, proxy: ScrollViewProxy, top: CGFloat, bottom: CGFloat) -> some View {
    ScrollView {
      LazyVStack(spacing: messageDensity.messageSpacing) {
        ForEach(messages.filter { !$0.isQuietBotTurn }, id: \.rowIdentity) { message in
          replyRow(message, bot: bot, proxy: proxy).id(message.rowIdentity)
          // The app's own card after the greeting, until the Bot has a name.
          if message.id == BotMutations.greetingID, bot.isProfile,
            bot.profile.map({ $0.name == BotRecord.defaultName }) ?? false
          {
            BotActionCard(title: BotAction.customize.title, systemImage: BotAction.customize.symbol) { bot.edit() }
          }
        }
        Color.clear.frame(height: 1).id(Self.bottomID)
      }
      .padding(.horizontal, Platform.isTouchDevice ? 16 : 14)
      .readableColumn()
    }
    .contentMargins(.top, top, for: .scrollContent)
    .contentMargins(.bottom, bottom + 10, for: .scrollContent)
    .defaultScrollAnchor(.bottom)
    .scrollDismissesKeyboard(.interactively)
    .onScrollGeometryChange(for: Bool.self) { scroll in
      (scroll.contentOffset.y + scroll.containerSize.height) >= scroll.contentSize.height + scroll.contentInsets.bottom - 60
    } action: { _, following in followsBottom = following }
    .simultaneousGesture(
      DragGesture(minimumDistance: 16)
        .updating($timeOffset) { value, offset, _ in
          let delta = value.translation
          if -delta.width > abs(delta.height) * 1.5 { offset = min(-delta.width, 84) }
        }
    )
  }

  private func replyRow(_ message: ChatMessage, bot: ThreadControls, proxy: ScrollViewProxy) -> some View {
    let selected = bot.reply?.id == message.id
    let mayReply = message.role != .system && message.record.state == .sent && bot.enabled && !bot.sending
    let begin: () -> Void = { if mayReply && bot.reply == nil { bot.reply = message } }
    return VStack(alignment: .trailing, spacing: 3) {
      bubble(message, onReply: mayReply ? begin : nil) { id in
        guard let original = messages.first(where: { $0.id == id }) else { return }
        withAnimation(reduceMotion ? nil : .snappy) { proxy.scrollTo(original.rowIdentity, anchor: .center) }
      }
      .modifier(ReplySwipe(enabled: mayReply, action: begin))
      .matchedGeometryEffect(id: message.rowIdentity, in: replySpace, properties: .position, isSource: !selected)
      .opacity(selected ? 0 : 1)
      if message.role == .user, isSynced, let last = messages.last,
         last.role == .assistant, last.record.parent == message.id, last.isStreaming || last.record.state == .sent {
        Text("Seen").font(.caption).foregroundStyle(.secondary).padding(.trailing, 8)
      }
    }
    .offset(x: reduceMotion ? 0 : -timeOffset)
    .overlay(alignment: .trailing) {
      if timeOffset > 0 {
        Text(Date(timeIntervalSince1970: Double(message.record.created) / 1000), style: .time)
          .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
          .padding(.horizontal, 4)
          .background(.regularMaterial, in: Capsule())
          .opacity(min(1, timeOffset / 58))
      }
    }
    .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: timeOffset == 0)
  }

  /// Short replies rest on the dock. A long reply uses all available height,
  /// starting at the top with its original text unabridged.
  private func focusedReply(_ message: ChatMessage) -> some View {
    let date = Date(timeIntervalSince1970: Double(message.record.created) / 1000)
    let original = bubble(message, focused: true)
      .environment(nil as SendFlight?)
      .fixedSize(horizontal: false, vertical: true)
    return VStack(spacing: 10) {
      Text(date.formatted(date: .abbreviated, time: .shortened))
        .font(.caption).foregroundStyle(.secondary)
      ViewThatFits(in: .vertical) {
        original
        ScrollView { original }.defaultScrollAnchor(.top)
      }
      .matchedGeometryEffect(id: message.rowIdentity, in: replySpace, properties: .position)
    }
    .padding(.horizontal, Platform.isTouchDevice ? 16 : 14)
    .readableColumn()
  }

  private var rows: some View {
    VStack(spacing: 0) {
      VStack(spacing: messageDensity.messageSpacing) {
        ForEach(shown, id: \.rowIdentity) { message in
          row(message)
          if let workSwitch, workSwitch.upgrade.after == message.id {
            WorkSwitchDivider(upgrade: workSwitch.upgrade, place: workSwitch.place)
          }
        }
        if let notice {
          ComposerNoticeBanner(text: notice, onDismiss: onDismissNotice)
            .transition(.opacity)
        }
      }
      // At the end of the reply and part of it: it sits under the reply's
      // last row at the reply's own spacing, not a message's, and scrolls
      // with the conversation rather than riding on the composer.
      if let conversation {
        RunningTasksLink(
          conversation: conversation, messages: messages, spacingAbove: messageDensity.bubbleInternalSpacing
        )
        .padding(.horizontal, 4)
      }
      Color.clear
        .frame(height: 1)
        .padding(.top, messageDensity.messageSpacing)
        .id(Self.bottomID)
    }
    .coordinateSpace(.named(Self.space))
    .padding(.horizontal, Platform.isTouchDevice ? 16 : 14)
    .readableColumn()
    .padding(.bottom, messageDensity.listVerticalPadding)
  }

  #if os(iOS)
    /// UIKit scrolling: the driver owns the insets and offset, which a SwiftUI
    /// scroll view keeps resetting.
    private var scroller: some View {
      ChatScrollView(
        driver: scrollDriver,
        topInset: topInset,
        first: shown.first?.id,
        hasEarlier: messages.count > windowSize,
        contains: { id in shown.contains { $0.id == id } },
        content: rows.environment(\.showBanner, showBanner).environment(flight).environment(app).environment(settings)
      )
      .ignoresSafeArea()
    }
  #else
    private var scroller: some View {
      ScrollView {
        rows
      }
      .scrollDismissesKeyboard(.interactively)
      // Plain `.bottom` anchor sets the INITIAL scroll position to the bottom.
      .defaultScrollAnchor(.bottom)
    }
  #endif

  /// Keeps room below the new turn so the sent message sits at the top
  /// while the reply fills in under it, with no scrolling as it grows.
  private func beginPin() {
    #if os(iOS)
      scrollDriver.followsGrowth = false
      sendScrollUntil = Date().addingTimeInterval(1)
      pinSentMessage()
    #else
      scrollDriver.scrollToBottom(intent: .send)
    #endif
  }

  #if os(iOS)
    private func pinSentMessage() {
      scrollDriver.pinnedTop = tailTop
      scrollDriver.scrollToBottom(intent: .send)
    }
  #endif

  private var streamingSignature: String {
    guard let tail = messages.last else { return "" }
    return [
      tail.id,
      tail.record.state.rawValue,
      String(tail.text.count),
      String(tail.thinking?.count ?? 0),
      String(tail.parts.count),
    ].joined(separator: ":")
  }
}

#if os(macOS)
  /// macOS keeps the list's own scrolling; the driver only follows the bottom
  /// while the person has not scrolled away.
  @MainActor
  @Observable
  private final class MessageListScrollDriver {
    private(set) var shouldShowScrollButton = false
    @ObservationIgnored var proxy: ScrollViewProxy?
    @ObservationIgnored private var followsBottom = true
    @ObservationIgnored var followsGrowth = true

    func detach() {
      proxy = nil
    }

    func contentChanged(intent _: MessageListScrollIntent) {
      if followsBottom && followsGrowth {
        scroll()
      }
    }

    func scrollToBottom(intent _: MessageListScrollIntent) {
      followsBottom = true
      scroll()
    }

    private func scroll() {
      proxy?.scrollTo(MessageListView.bottomID, anchor: .bottom)
    }
  }
#endif

/// Its own view, so the button showing or hiding redraws only the button,
/// never the list's rows.
private struct ScrollButtonLayer: View {
  var driver: MessageListScrollDriver

  var body: some View {
    // Animated here, not on the list: an animation on the list would
    // animate every row whenever the button shows or hides.
    ZStack {
      if driver.shouldShowScrollButton {
        ScrollToBottomButton {
          driver.scrollToBottom(intent: .button)
        }
        #if os(iOS)
          .modifier(AboveComposer(cover: driver.composerCover))
        #else
          .padding(.bottom, 14)
        #endif
        .transition(.scale(scale: 0.88).combined(with: .opacity))
      }
    }
    .animation(.easeOut(duration: 0.16), value: driver.shouldShowScrollButton)
    #if os(iOS)
      // Only the composer's cover places it: the cover is measured from the
      // screen's bottom edge and already holds the keyboard and the home
      // indicator, so either safe area would lift it twice.
      .ignoresSafeArea(.all, edges: .bottom)
    #endif
  }
}

/// Why the list is scrolling.
enum MessageListScrollIntent {
  case initial
  case content
  case streaming
  case send
  case button
}

#if os(iOS)
  /// Keeps the scroll button above the docked composer, which floats over the
  /// list instead of taking room from it.
  struct AboveComposer: ViewModifier {
    var cover: ComposerCover

    func body(content: Content) -> some View {
      content.padding(.bottom, cover.height + 10)
    }
  }
#endif

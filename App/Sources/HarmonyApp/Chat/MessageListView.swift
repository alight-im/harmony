import AlightUIOutsiderUI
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
    let messages = messages.filter { $0.id != ConversationModel.waitingMessagesID }
    guard let last = messages.last, last.isStreaming else { return [] }
    guard last.role == .assistant, messages.count > 1, messages[messages.count - 2].role == .user
    else { return [last.id] }
    return [last.id, messages[messages.count - 2].id]
  }

  private func row(_ message: ChatMessage) -> some View {
    MessageBubbleView(
      message: message,
      messageDensity: messageDensity,
      showsControls: !liveIDs.contains(message.id),
      isBusy: isBusy,
      onEdit: { onEdit(message) },
      onRetry: { onRetry(message) },
      onSelectVersion: onSelectVersion,
      onOpenArtifact: onOpenArtifact
    )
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
            dock?.onMove = { top in driver.composerMoved(to: top) }
            driver.onAttach = { [weak dock = dock] scrollView in dock?.scrollView = scrollView }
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
    .padding(.horizontal, Platform.isTouchDevice ? ComposerBar.restingSideInset + 1 : 14)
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
        content: rows.environment(\.showBanner, showBanner).environment(flight)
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

import HarmonyClient
import HarmonyCore
import AlightUIOutsiderUI
import SwiftUI

#if os(iOS)
  import UIKit
#endif

/// The sidebar: the top-level destinations, the conversations in a
/// folding Pinned group and in Chats, and the floating bottom controls for a
/// new chat, search and settings.
struct SidebarLayerView: View {
  /// Asks the shell to show something once the sidebar has closed.
  var navigate: (PendingNavigation) -> Void
  /// Asks the shell to show something behind the sidebar, leaving it open.
  var show: (PendingNavigation) -> Void
  var playback: SidebarPlayback?
  @Environment(BrowserStore.self) private var browser: BrowserStore?
  @Environment(AppModel.self) private var model
  @Environment(SessionManager.self) private var session
  @Environment(DockedComposerMetrics.self) private var composerMetrics
  /// Settings, search and the conversations' prompts are presented by the
  /// shell, over the whole window (``ShellPresentation``).
  @Environment(\.presentFromShell) private var presentFromShell
  @Environment(\.settingsZoomNamespace) private var settingsZoomNamespace
  /// Whether the Pinned group is open.
  @State private var pinnedExpanded = true
  /// Whether every pinned conversation shows, not only the first few.
  @State private var showsAllPinned = false
  /// How many pinned conversations show before "Show more".
  private static let pinnedShown = 5
  @State private var prefetch = SidebarPrefetch()

  var body: some View {
    if let browser {
      sidebar.switchesSpaces(browser)
    } else {
      sidebar
    }
  }

  private var sidebar: some View {
    ScrollView {
      history
      .padding(.horizontal, 18)
      .padding(.top, topInset)
      .modifier(TransitionLayer(playback: playback, part: .list))
    }
    .onScrollGeometryChange(for: SidebarPrefetch.Sample.self) { scroll in
      SidebarPrefetch.Sample(y: scroll.contentOffset.y, height: scroll.containerSize.height,
                             remaining: scroll.contentSize.height - scroll.visibleRect.maxY)
    } action: { _, sample in
      if prefetch.approachingEnd(sample) { model.list.loadMoreConversations() }
    }
    .onChange(of: model.list.hasMoreConversations) { _, more in
      if more, prefetch.nearEnd { model.list.loadMoreConversations() }
    }
    .scrollIndicators(.hidden)
    .scrollDisabled(playback?.acceptsSidebarTouches == false)
    .scrollEdgeEffectStyle(.soft, for: .top)
    .scrollEdgeEffectStyle(.soft, for: .bottom)
    .safeAreaBar(edge: .bottom) {
      if let browser {
        VStack(spacing: 0) {
          SpaceSwitcher(browser: browser)
          bottomArea
        }
      } else {
        bottomArea
      }
    }
    .ignoresSafeArea()
    .modifier(TransitionLayer(playback: playback, part: .foreground))
  }

  private var bottomArea: some View {
    HStack {
      newChatButton.modifier(TransitionLayer(playback: playback, part: .newChat))
      Spacer(minLength: 12)
      quickControls.modifier(TransitionLayer(playback: playback, part: .controls))
    }
    .padding(.horizontal, bottomEdgeSpacing)
    .padding(.top, 8)
    .padding(.bottom, bottomEdgeSpacing + Self.bottomOverhang)
    .frame(maxWidth: .infinity)
  }

  /// Keep the scroll view, conversation rows and glass controls out of the refresh loop.
  private struct TransitionLayer: ViewModifier {
    enum Part { case foreground, list, newChat, controls }
    let playback: SidebarPlayback?
    let part: Part

    func body(content: Content) -> some View {
      if let frame = playback?.frame {
        switch part {
        case .foreground: content.opacity(frame.foregroundOpacity)
        case .list: content.offset(x: frame.offset).opacity(frame.relativeOpacity(frame.list))
        case .newChat: content.opacity(frame.relativeOpacity(frame.newChat))
        case .controls: content.opacity(frame.relativeOpacity(frame.controls))
        }
      } else {
        content
      }
    }
  }

  // MARK: Conversations

  private var history: some View {
    let sections = ConversationSections(model.list.conversations)
    let pinned = sections.pinned
    let recent = SidebarHistory(sections.recent)
    // The drawer can be laid out while hidden, before the replica publishes
    // its first page. Measure the opening rows together with the header.
    // Only the scroll view virtualizes content, with one child per older row.
    return LazyVStack(alignment: .leading, spacing: 4) {
      VStack(alignment: .leading, spacing: 4) {
        VStack(spacing: 10) {
          SidebarHeaderView(onSwitch: { show(.newConversation) })
            .padding(.leading, Platform.isTouchDevice ? 10 : 0)
          pages
        }
        if let temporary = model.temporaryConversation {
          SidebarSectionTitle(title: "Temporary")
          row(temporary)
        }
        if !pinned.isEmpty {
          SidebarSectionTitle(title: "Pinned", isExpanded: $pinnedExpanded)
          if pinnedExpanded {
            ForEach(showsAllPinned ? pinned : Array(pinned.prefix(Self.pinnedShown))) { row($0, pinned: true) }
            if pinned.count > Self.pinnedShown {
              Text(showsAllPinned ? "Show less" : "Show more")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, minHeight: AlightMetrics.minimumTapTarget, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture { withAnimation(.snappy(duration: 0.25)) { showsAllPinned.toggle() } }
                .accessibilityAddTraits(.isButton)
            }
          }
        }
        if !recent.opening.isEmpty {
          SidebarSectionTitle(title: Platform.isTouchDevice ? "Chats" : "Recents")
          ForEach(recent.opening) { row($0) }
        }
      }
      ForEach(recent.older) { conversation in
        HStack(spacing: 0) { row(conversation) }
      }
      if model.list.isLoadingMore {
        ProgressView()
          .frame(maxWidth: .infinity)
          .padding(.vertical, 12)
      }
      if !model.list.isSynced && !model.list.isLoadingMore {
        ProgressView().accessibilityLabel("Syncing chats")
          .frame(maxWidth: .infinity)
          .padding(.top, 24)
      }
    }
    .warmConversationOrder((pinned + sections.recent).map(\.conversation))
  }

  private func row(_ conversation: ConversationRecord, pinned: Bool = false) -> some View {
    SidebarConversationRow(
      conversation: conversation,
      isSelected: model.route == .conversation(id: conversation.conversation, project: conversation.project),
      showsKindIcon: pinned,
      onSelect: {
        navigate(.conversation(id: conversation.conversation, project: conversation.project, kind: conversation.kind))
      }
    )
    .warmsConversation(playback?.acceptsSidebarTouches == false ? nil : conversation.conversation)
  }

  // MARK: Pages

  /// The phone keeps Bot in the tab bar. Larger layouts also offer it here.
  private var pages: some View {
    VStack(alignment: .leading, spacing: 3) {
      if Platform.isTouchDevice {
        navButton(title: "Home", icon: "house") {
          model.mode = .chat
          navigate(.newConversation)
        }
        if !Platform.isPhone {
          navButton(title: "Bot", image: Face.navigationIcon) { navigate(.page(.bot)) }
        }
        navButton(title: "Work", icon: "chevron.left.forwardslash.chevron.right") {
          model.mode = .work
          navigate(.page(.work))
        }
        navButton(title: "More", icon: "circle.grid.2x2") { navigate(.page(.more)) }
      } else {
        navButton(title: "Bot", image: Face.navigationIcon) { navigate(.page(.bot)) }
        navButton(title: "Projects", icon: "folder") { navigate(.page(.projects)) }
        navButton(title: "Library", icon: "books.vertical") { navigate(.page(.library)) }
        navButton(title: "Apps", icon: "square.grid.2x2") { navigate(.page(.apps)) }
        navButton(title: "Paper", icon: "doc.richtext") { navigate(.page(.paper)) }
      }
    }
  }

  private func navButton(title: String, icon: String, action: @escaping () -> Void) -> some View {
    navButton(title: title, image: Image(systemName: icon), action: action)
  }

  private func navButton(title: String, image: Image, action: @escaping () -> Void) -> some View {
    HStack(spacing: 16) {
      image
        .font(Platform.isTouchDevice ? .title2.weight(.medium) : .body)
        .frame(width: 27, alignment: .leading)
      Text(title)
        .lineLimit(1)
      Spacer()
    }
    .font(Platform.isTouchDevice ? .title2.weight(.medium) : .body)
    .foregroundStyle(.primary)
    .padding(.horizontal, Platform.isTouchDevice ? 10 : 6)
    .frame(minHeight: Platform.isTouchDevice ? 53 : AlightMetrics.minimumTapTarget)
    .contentShape(Rectangle())
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(title)
    .sidebarTap(action)
  }

  // MARK: Bottom bar

  /// How far the list and its bar reach below the window's bottom edge.
  ///
  /// UIKit keeps a scroll view's bottom edge effect out from under the
  /// keyboard (`ScrollPocketExcludesKeyboard`): when the keyboard's frame
  /// covers the scroll view down to exactly its bottom edge, the effect is
  /// laid out as if the scroll view ended near the keyboard's top. It reads
  /// the keyboard from the window, whatever safe area the view takes, so the
  /// page's keyboard, still up and held transparent behind the open sidebar,
  /// put the list's soft edge in a band across the rows instead of behind the
  /// buttons. A list that ends below the keyboard's bottom edge is not
  /// covered down to its own, and UIKit leaves its edge effect alone. The
  /// extra point is off screen, and the bar's padding takes it back, so
  /// nothing on screen moves. The shell makes the sidebar's host this much
  /// taller than the window: padding inside the host cannot, since SwiftUI
  /// keeps the scroll view to the host's own height.
  static var bottomOverhang: CGFloat {
    #if os(iOS)
      return 1
    #else
      return 0
    #endif
  }

  /// Equal spacing from the leading, trailing and bottom edges of the window
  /// so the floating bottom buttons sit concentrically inside the corners.
  private var bottomEdgeSpacing: CGFloat {
    #if os(iOS) && !targetEnvironment(macCatalyst)
      return 34
    #else
      return 16
    #endif
  }

  private var signedInUser: HarmonyUser? {
    if case .signedIn(let user) = session.state { return user }
    return nil
  }

  /// Search and profile/settings as separate real-sized liquid-glass circular
  /// buttons (no wrapping capsule cap box).
  private var quickControls: some View {
    HStack(spacing: 10) {
      Button { presentFromShell(.search) } label: {
        Image(systemName: "magnifyingglass")
          .font(.title3.weight(.medium))
          .foregroundStyle(.primary)
          .frame(width: AlightMetrics.floatingButtonSize, height: AlightMetrics.floatingButtonSize)
          .glassCircle()
          .expandedTapArea(Constants.floatingButtonTapOutset)
      }
      .buttonStyle(.plain)
      .accessibilityLabel("Search chats")
      #if os(iOS)
        if let settingsZoomNamespace {
          SidebarProfileButton(user: signedInUser) {
            presentFromShell(.settings)
          }
          .matchedTransitionSource(id: "harmony.settings.profile", in: settingsZoomNamespace) { config in
            config.clipShape(RoundedRectangle(cornerRadius: AlightMetrics.floatingButtonSize / 2, style: .continuous))
          }
        } else {
          SidebarProfileButton(user: signedInUser) {
            presentFromShell(.settings)
          }
        }
      #else
        SidebarProfileButton(user: signedInUser) {
          presentFromShell(.settings)
        }
      #endif
    }
  }

  /// The new-chat button at its natural size with liquid-glass primary capsule.
  private var newChatButton: some View {
    Button {
      model.mode = .chat
      navigate(.newConversation)
    } label: {
      HStack(spacing: 8) {
        Image(systemName: "square.and.pencil")
          .font(.title3.weight(.semibold))
        Text("New")
          .font(.body.weight(.semibold))
      }
      .foregroundStyle(Color.alightOnPrimary)
      .padding(.horizontal, 18)
      .padding(.vertical, 12)
      .glassPrimaryCapsule()
      .contentShape(Capsule())
      .expandedTapArea(Constants.floatingButtonTapOutset)
    }
    .buttonStyle(.plain)
    .accessibilityLabel("New chat")
  }

  private var topInset: CGFloat {
    #if os(iOS) && !targetEnvironment(macCatalyst)
      return composerMetrics.resolvedTopInset + 14
    #elseif os(iOS)
      let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene
      return (scene?.keyWindow?.safeAreaInsets.top ?? 0) + 14
    #else
      return 55
    #endif
  }
}

/// Shares the loaded array between the always-measured rows and the lazy tail.
/// Both slices are constant-time, including when a page arrives during a drag.
@MainActor
struct SidebarHistory {
  let opening: ArraySlice<ConversationRecord>
  let older: ArraySlice<ConversationRecord>

  init(_ rows: [ConversationRecord]) {
    opening = rows.prefix(ConversationListModel.warmConversationCount)
    older = rows.dropFirst(opening.count)
  }
}

private final class SidebarPrefetch {
  struct Sample: Equatable {
    let y: CGFloat
    let height: CGFloat
    let remaining: CGFloat
  }

  private var last: (CGFloat, TimeInterval)?
  private(set) var nearEnd = false

  func approachingEnd(_ sample: Sample) -> Bool {
    guard sample.height > 0 else { return false }
    let now = ProcessInfo.processInfo.systemUptime
    let elapsed = now - (last?.1 ?? now)
    let delta = sample.y - (last?.0 ?? sample.y)
    last = (sample.y, now)
    let speed = elapsed > 0 && elapsed < 0.3 ? max(0, delta / elapsed) : 0
    // Keep at least one viewport ready, expanding to four while flinging.
    let lead = min(4 * sample.height, sample.height + 0.65 * speed)
    nearEnd = sample.remaining < lead
    return nearEnd && delta >= 0
  }
}

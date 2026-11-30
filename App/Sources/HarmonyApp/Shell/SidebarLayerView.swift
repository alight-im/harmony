import HarmonyClient
import HarmonyCore
import HarmonyUI
import SwiftUI

#if os(iOS)
  import UIKit
#endif

/// The sidebar: the header, the page rows (Projects, Library, Apps, Images),
/// the conversations in a folding Pinned group and in Recents, and the bottom
/// bar with the new-chat button and the profile picture.
struct SidebarLayerView: View {
  /// Asks the shell to show something once the sidebar has closed.
  var navigate: (PendingNavigation) -> Void
  /// Asks the shell to show something behind the sidebar, leaving it open.
  var show: (PendingNavigation) -> Void
  @Environment(AppModel.self) private var model
  @Environment(SessionManager.self) private var session
  @Environment(DockedComposerMetrics.self) private var composerMetrics
  @State private var showSettings = false
  /// Where the profile page zooms from and back to: the profile button.
  @Namespace private var profileZoom
  @State private var showSearch = false
  /// Whether the Pinned group is open.
  @State private var pinnedExpanded = true
  /// Whether every pinned conversation shows, not only the first few.
  @State private var showsAllPinned = false
  /// How many pinned conversations show before "Show more".
  private static let pinnedShown = 5
  /// How many locally loaded rows are drawn; the server pages separately.
  @State private var recentsShown = 40

  var body: some View {
    VStack(spacing: 0) {
      SidebarHeaderView(
        // Switching between Chat and Work keeps the sidebar open, so the
        // new mode's conversations can be picked straight away.
        onSwitch: { show(.newConversation) },
        onSearch: { showSearch = true })
        .padding(.horizontal, 18)
        .padding(.top, topInset)
        .padding(.bottom, 18)
      ScrollView {
        // The first section title brings its own space above it, as it
        // does between Pinned and Recents: no extra gap after the pages.
        VStack(spacing: 0) {
          pages
          conversations
        }
        .padding(.horizontal, 18)
      }
      .scrollIndicators(.hidden)
      // Rows blur away under the fixed bottom controls.
      .scrollEdgeEffectStyle(.soft, for: .bottom)
      .safeAreaBar(edge: .bottom) { bottomArea }
    }
    // No outer safe area at all, the keyboard's included: the page's
    // keyboard stays up while the sidebar is open, and neither the list's
    // edge nor the buttons may move with it. The top and the buttons are
    // placed by hand, from the window's own insets; the bar's own inset
    // still applies inside.
    .ignoresSafeArea()
    #if os(iOS)
      // The profile page fills the screen, top included, yet a swipe down
      // closes it: a full-screen cover that zooms out of the profile button,
      // whose system transition follows the finger back into it.
      .fullScreenCover(isPresented: $showSettings) {
        SettingsView { showSettings = false }
          .navigationTransition(.zoom(sourceID: Self.profileZoomID, in: profileZoom))
      }
    #else
      .sheet(isPresented: $showSettings) {
        SettingsView { showSettings = false }
      }
    #endif
    #if os(iOS)
      .fullScreenCover(isPresented: $showSearch) { search }
    #else
      .sheet(isPresented: $showSearch) { search.frame(minWidth: 560, minHeight: 520) }
    #endif
  }

  /// The profile button's id in ``profileZoom``.
  private static let profileZoomID = "profile"

  private var search: some View {
    SearchScreen { destination in
      showSearch = false
      navigate(destination)
    }
  }

  // MARK: Conversations

  /// On touch devices the sidebar lists the regular chats only, whatever the
  /// tab: Work conversations have their own list on the Work tab. The Mac's
  /// sidebar is its navigation, so it lists both, marking the work ones.
  private var chatsOnly: Bool { Platform.isTouchDevice }

  @ViewBuilder
  private var conversations: some View {
    let sections = model.list.sections
    let pinned = chatsOnly ? sections.pinned.filter { $0.kind != .work } : sections.pinned
    let recent = chatsOnly ? sections.recent.filter { $0.kind != .work } : sections.recent
    LazyVStack(alignment: .leading, spacing: 4) {
      if let temporary = model.temporaryConversation, !chatsOnly || temporary.kind != .work {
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
              .frame(maxWidth: .infinity, minHeight: Constants.minimumTapTarget, alignment: .leading)
              .contentShape(Rectangle())
              .onTapGesture { withAnimation(.snappy(duration: 0.25)) { showsAllPinned.toggle() } }
              .accessibilityAddTraits(.isButton)
          }
        }
      }
      if !recent.isEmpty {
        SidebarSectionTitle(title: "Recents")
        let shown = Array(recent.prefix(recentsShown))
        ForEach(shown) { conversation in
          row(conversation)
            .onAppear {
              if conversation.id == shown.last?.id {
                if recentsShown < recent.count { recentsShown += 40 }
                else { model.list.loadMoreConversations() }
              }
            }
        }
      }
      if model.list.isLoadingMore {
        ProgressView()
          .frame(maxWidth: .infinity)
          .padding(.vertical, 12)
      }
      if !model.list.isSynced && model.list.conversations.isEmpty {
        ProgressView()
          .frame(maxWidth: .infinity)
          .padding(.top, 24)
      }
    }
    .warmConversationOrder((pinned + recent).map(\.conversation))
  }

  private func row(_ conversation: ConversationRecord, pinned: Bool = false) -> some View {
    SidebarConversationRow(
      conversation: conversation,
      isSelected: model.route == .conversation(id: conversation.conversation, project: conversation.project),
      marksWork: !chatsOnly,
      showsKindIcon: pinned,
      onSelect: {
        navigate(.conversation(id: conversation.conversation, project: conversation.project, kind: conversation.kind))
      }
    )
    .warmsConversation(conversation.conversation)
  }

  // MARK: Pages

  /// Page links. On touch the tab bar already covers Projects, Work, Apps
  /// and Library, so only the pages without a tab stay here; the Mac's
  /// sidebar is the navigation, so it lists all of them.
  private var pages: some View {
    LazyVStack(alignment: .leading, spacing: 4) {
      if !Platform.isTouchDevice {
        navButton(title: "Projects", icon: "folder", route: .projects)
        navButton(title: "Library", icon: "books.vertical", route: .library)
        navButton(title: "Apps", icon: "square.grid.2x2", route: .apps)
      }
      navButton(title: "Paper", icon: "doc.richtext", route: .paper)
      navButton(title: "Images", icon: "photo.on.rectangle", route: .images)
    }
  }

  private func navButton(title: String, icon: String, route: AppRoute) -> some View {
    HStack(spacing: 12) {
      Image(systemName: icon)
        .frame(width: 22)
      Text(title)
        .lineLimit(1)
      Spacer()
    }
    .font(.body)
    .foregroundStyle(.primary)
    .padding(.horizontal, 8)
    .frame(minHeight: Constants.minimumTapTarget)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(title)
    .sidebarTap { navigate(.page(route)) }
  }

  // MARK: Bottom bar

  /// The bottom bar, over the system's soft edge, pinned to the window's
  /// bottom: a new chat on the left and the profile picture on the right.
  private var bottomArea: some View {
    HStack(spacing: 10) {
      newChatButton
      Spacer(minLength: 8)
      SidebarProfileButton(user: currentUser, action: { showSettings = true })
        #if os(iOS)
          .matchedTransitionSource(id: Self.profileZoomID, in: profileZoom)
        #endif
    }
    .padding(.horizontal, 18)
    .padding(.top, 8)
    // The bar hangs below the window with the list; the buttons do not.
    .padding(.bottom, buttonsBottom + Self.bottomOverhang)
    .frame(maxWidth: .infinity)
  }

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

  /// From the window's bottom to the buttons' bottom edge: on a phone, their
  /// middle sits level with the middle of the composer's button row beside
  /// them (``DockedComposerMetrics/rowCenter``), so both rows read as one.
  private var buttonsBottom: CGFloat {
    #if os(iOS) && !targetEnvironment(macCatalyst)
      return max(0, composerMetrics.rowCenter - Constants.floatingButtonSize / 2)
    #else
      return 12
    #endif
  }

  private var currentUser: HarmonyUser? {
    if case .signedIn(let user) = session.state { user } else { nil }
  }

  /// The compose button: a new chat.
  private var newChatButton: some View {
    Button {
      navigate(.newConversation)
    } label: {
      Label("Chat", systemImage: "square.and.pencil")
        .font(.body.weight(.semibold))
        .foregroundStyle(Color.harmonyPrimaryButtonForeground)
        .padding(.horizontal, 18)
        .frame(height: Constants.floatingButtonSize)
        .glassEffect(.regular.tint(Color.harmonyPrimaryButtonBackground).interactive(), in: Capsule())
        .contentShape(Capsule())
        .expandedTapArea(Constants.floatingButtonTapOutset)
    }
    .buttonStyle(.plain)
    .accessibilityLabel("New chat")
  }

  private var topInset: CGFloat {
    #if os(iOS) && !targetEnvironment(macCatalyst)
      return composerMetrics.resolvedTopInset
    #elseif os(iOS)
      let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene
      return scene?.keyWindow?.safeAreaInsets.top ?? 0
    #else
      return 55
    #endif
  }
}

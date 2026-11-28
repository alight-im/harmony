import HarmonyClient
import HarmonyCore
import HarmonyUI
import SwiftUI

#if os(iOS)
  import UIKit
#endif

/// The sidebar: the header, the page rows (Projects, Library, Apps, Images), the conversations in no project in Pinned and Recents, and the
/// profile and New Chat buttons.
struct SidebarLayerView: View {
  /// Asks the shell to show something once the sidebar has closed.
  var navigate: (PendingNavigation) -> Void
  /// Asks the shell to show something behind the sidebar, leaving it open.
  var show: (PendingNavigation) -> Void
  @Environment(AppModel.self) private var model
  @Environment(SessionManager.self) private var session
  @Environment(DockedComposerMetrics.self) private var composerMetrics
  @State private var showSettings = false
  @State private var showSearch = false
  /// How many locally loaded rows are drawn; the server pages separately.
  @State private var recentsShown = 40

  var body: some View {
    ScrollView {
      VStack(spacing: 18) {
        SidebarHeaderView(
          // Switching between Chat and Work keeps the sidebar open, so the
          // new mode's conversations can be picked straight away.
          onSwitch: { show(.newConversation) },
          onSearch: { showSearch = true })
        pages
        conversations
      }
      .padding(.horizontal, 18)
      .padding(.top, topInset)
    }
    .scrollIndicators(.hidden)
    // The system's soft edge: rows blur away under the buttons, as in
    // Apple's and Claude's sidebars. The bar also keeps the last rows
    // scrollable clear of the buttons.
    .scrollEdgeEffectStyle(.soft, for: .bottom)
    .safeAreaBar(edge: .bottom) { bottomArea }
    // No outer safe area at all, the keyboard's included: the page's
    // keyboard stays up while the sidebar is open, and neither the list's
    // edge nor the buttons may move with it. The top and the buttons are
    // placed by hand, from the window's own insets; the bar's own inset
    // still applies inside.
    .ignoresSafeArea()
    .sheet(isPresented: $showSettings) {
      SettingsView { showSettings = false }
    }
    #if os(iOS)
      .fullScreenCover(isPresented: $showSearch) { search }
    #else
      .sheet(isPresented: $showSearch) { search.frame(minWidth: 560, minHeight: 520) }
    #endif
  }

  private var search: some View {
    SearchScreen { destination in
      showSearch = false
      navigate(destination)
    }
  }

  // MARK: Conversations

  /// On the Work tab the sidebar lists only work conversations; elsewhere it
  /// lists them mixed, with a hammer on the work ones.
  private var workOnly: Bool { model.selectedTab == .work }

  @ViewBuilder
  private var conversations: some View {
    let sections = model.list.sections
    let pinned = workOnly ? sections.pinned.filter { $0.kind == .work } : sections.pinned
    let recent = workOnly ? sections.recent.filter { $0.kind == .work } : sections.recent
    LazyVStack(alignment: .leading, spacing: 4) {
      if let temporary = model.temporaryConversation, !workOnly || temporary.kind == .work {
        SidebarSectionTitle(title: "TEMPORARY")
        row(temporary)
      }
      if !pinned.isEmpty {
        SidebarSectionTitle(title: "PINNED")
        ForEach(pinned) { row($0) }
      }
      if !recent.isEmpty {
        // No title and no gap: recents run straight on from pinned chats.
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
  }

  private func row(_ conversation: ConversationRecord) -> some View {
    SidebarConversationRow(
      conversation: conversation,
      isSelected: model.route == .conversation(id: conversation.conversation, project: conversation.project),
      marksWork: !workOnly,
      onSelect: { navigate(.conversation(id: conversation.conversation, project: conversation.project)) }
    )
  }

  // MARK: Pages

  /// Page links. On touch the tab bar already covers Projects, Work and
  /// Library, so only the pages without a tab stay here; the Mac's sidebar
  /// is the navigation, so it lists all of them.
  private var pages: some View {
    LazyVStack(alignment: .leading, spacing: 4) {
      if !Platform.isTouchDevice {
        navButton(title: "Projects", icon: "folder", route: .projects)
        navButton(title: "Library", icon: "books.vertical", route: .library)
      }
      navButton(title: "Paper", icon: "doc.richtext", route: .paper)
      navButton(title: "Apps", icon: "square.grid.2x2", route: .apps)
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

  /// The buttons in the bottom bar, over the system's soft edge, pinned to
  /// the window's bottom.
  private var bottomArea: some View {
    HStack {
      SidebarProfileButton(user: currentUser, action: { showSettings = true })
      Spacer()
      newChatButton
    }
    .padding(.horizontal, 12)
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

  private var newChatButton: some View {
    Button {
      navigate(.newConversation)
    } label: {
      Label("New Chat", systemImage: "plus")
        .font(.callout.weight(.semibold))
        .foregroundStyle(Color.harmonyPrimaryButtonForeground)
        .padding(.horizontal, 16)
        .frame(height: Constants.floatingButtonSize)
        .glassEffect(.regular.tint(Color.harmonyPrimaryButtonBackground).interactive(), in: Capsule())
        .expandedTapArea(Constants.floatingButtonTapOutset)
    }
    .buttonStyle(.plain)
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

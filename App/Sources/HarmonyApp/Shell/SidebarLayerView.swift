import HarmonyClient
import HarmonyCore
import AlightUI
import SwiftUI

#if os(iOS)
  import UIKit
#endif

/// The sidebar's primary destinations, the conversations in a
/// folding Pinned group and in Chats, and the floating bottom controls for a
/// new chat, search and settings.
struct SidebarLayerView: View {
  /// Asks the shell to show something once the sidebar has closed.
  var navigate: (PendingNavigation) -> Void
  /// Asks the shell to show something behind the sidebar, leaving it open.
  var show: (PendingNavigation) -> Void
  /// The full-window sidebar's close action, set only on a phone. The
  /// sidebar draws no close button (a swipe or a tap on the page closes it);
  /// when this is set, each row fills its width as a tap target.
  var onClose: (() -> Void)? = nil
  /// Whether this is the phone's full-window sidebar, laid out large: big
  /// destination rows, prominent section titles and a bare list under the
  /// floating buttons.
  private var isFullWindow: Bool { onClose != nil }
  @Environment(AppModel.self) private var model
  @Environment(DockedComposerMetrics.self) private var composerMetrics
  /// Settings, search and the conversations' prompts are presented by the
  /// shell, over the whole window (``ShellPresentation``).
  @Environment(\.presentFromShell) private var presentFromShell
  /// Whether the Pinned group is open.
  @State private var pinnedExpanded = true
  /// Whether every pinned conversation shows, not only the first few.
  @State private var showsAllPinned = false
  /// How many pinned conversations show before "Show more".
  private static let pinnedShown = 5
  /// How many locally loaded rows are drawn; the server pages separately.
  @State private var recentsShown = 40

  var body: some View {
    ScrollView {
      VStack(spacing: 10) {
        if !Platform.isTouchDevice {
          SidebarHeaderView(
            // Switching between Chat and Work keeps the sidebar open, so the
            // new mode's conversations can be picked straight away.
            onSwitch: { show(.newConversation) })
        }
        VStack(spacing: 0) {
          pages
            .padding(.bottom, isFullWindow ? 14 : 0)
          conversations
        }
      }
      .padding(.horizontal, 18)
      .padding(.top, topInset)
    }
    .scrollIndicators(.hidden)
    // Keep the last rows scrollable clear of the floating actions; the
    // full-window list runs bare under them.
    .scrollEdgeEffectStyle(.soft, for: .bottom)
    .scrollEdgeEffectHidden(isFullWindow, for: .bottom)
    .safeAreaBar(edge: .bottom) { bottomArea }
    // No outer safe area at all, the keyboard's included: the page's
    // keyboard stays up while the sidebar is open, and neither the list's
    // edge nor the buttons may move with it. The top and the buttons are
    // placed by hand, from the window's own insets; the bar's own inset
    // still applies inside.
    .ignoresSafeArea()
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
    LazyVStack(alignment: .leading, spacing: isFullWindow ? 1 : 4) {
      if let temporary = model.temporaryConversation, !chatsOnly || temporary.kind != .work {
        SidebarSectionTitle(title: "Temporary", prominent: isFullWindow)
        row(temporary)
      }
      if !pinned.isEmpty {
        SidebarSectionTitle(title: "Pinned", isExpanded: $pinnedExpanded, prominent: isFullWindow)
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
        SidebarSectionTitle(title: Platform.isTouchDevice ? "Chats" : "Recents", prominent: isFullWindow)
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
      fillsRow: isFullWindow,
      onSelect: {
        navigate(.conversation(id: conversation.conversation, project: conversation.project, kind: conversation.kind))
      }
    )
    .warmsConversation(conversation.conversation)
  }

  // MARK: Pages

  private var pages: some View {
    VStack(alignment: .leading, spacing: isFullWindow ? 0 : 2) {
      if isFullWindow {
        ForEach(HarmonyTab.allCases, id: \.self) { tab in
          destinationRow(title: tab.title, icon: tab.systemImage, isSelected: tab == model.selectedTab) {
            navigate(.tab(tab))
          }
        }
        Menu {
          exploreItems
        } label: {
          destinationLabel(title: "Explore", icon: "sparkle.magnifyingglass")
        }
        .buttonStyle(.plain)
      } else if Platform.isTouchDevice {
        ForEach(HarmonyTab.allCases, id: \.self) { tab in
          navButton(title: tab.title, icon: tab.systemImage, isSelected: tab == model.selectedTab) {
            navigate(.tab(tab))
          }
        }
        Menu {
          exploreItems
        } label: {
          Label("Explore", systemImage: "sparkle.magnifyingglass")
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, 10)
            .frame(minHeight: Constants.minimumTapTarget, alignment: .leading)
            .contentShape(Rectangle())
        }
        .foregroundStyle(.secondary)
        .buttonStyle(.plain)
      } else {
        navButton(title: "Projects", icon: "folder") { navigate(.page(.projects)) }
        navButton(title: "Library", icon: "books.vertical") { navigate(.page(.library)) }
        navButton(title: "Apps", icon: "square.grid.2x2") { navigate(.page(.apps)) }
        navButton(title: "Paper", icon: "doc.richtext") { navigate(.page(.paper)) }
        navButton(title: "Images", icon: "photo.on.rectangle") { navigate(.page(.images)) }
      }
    }
  }

  @ViewBuilder private var exploreItems: some View {
    Button("Recent chats overview", systemImage: "clock") { navigate(.page(.overview)) }
    Button("More in Harmony", systemImage: "ellipsis.circle") { navigate(.page(.more)) }
  }

  /// A destination in the full-window sidebar: a large title after its icon,
  /// with no fill, the current one marked by weight alone.
  private func destinationRow(
    title: String, icon: String, isSelected: Bool, action: @escaping () -> Void
  ) -> some View {
    destinationLabel(title: title, icon: icon, isSelected: isSelected)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(title)
      .accessibilityAddTraits(isSelected ? .isSelected : [])
      .sidebarTap(action)
  }

  private func destinationLabel(title: String, icon: String, isSelected: Bool = false) -> some View {
    HStack(spacing: 16) {
      Image(systemName: icon)
        .font(.title3)
        .frame(width: 28)
      Text(title)
        .font(.title2.weight(isSelected ? .medium : .regular))
        .lineLimit(1)
    }
    .foregroundStyle(.primary)
    .padding(.horizontal, 10)
    .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
    .contentShape(Rectangle())
  }

  private func navButton(
    title: String, icon: String, isSelected: Bool = false, action: @escaping () -> Void
  ) -> some View {
    HStack(spacing: 12) {
      Image(systemName: icon)
        .font(.body.weight(.medium))
        .foregroundStyle(isSelected ? Color.alightAccent : Color.secondary)
        .frame(width: 25)
      Text(title)
        .font(.body.weight(isSelected ? .semibold : .regular))
        .lineLimit(1)
    }
    .padding(.horizontal, 10)
    .frame(maxWidth: .infinity, minHeight: Constants.minimumTapTarget, alignment: .leading)
    .alightSurface(.tinted(isSelected ? Color.alightAccentSoft : .clear), in: RoundedRectangle(cornerRadius: 12))
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(title)
    .accessibilityAddTraits(isSelected ? .isSelected : [])
    .sidebarTap(action)
  }

  // MARK: Bottom bar

  /// The bottom bar, over the system's soft edge, pinned to the window's
  /// bottom: the labeled New capsule opposite search and settings.
  private var bottomArea: some View {
    HStack {
      newChatButton
      Spacer(minLength: 12)
      quickControls
    }
    .padding(.horizontal, 16)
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

  /// Search and settings are separate tap targets inside one glass capsule.
  private var quickControls: some View {
    HStack(spacing: 0) {
      Button { presentFromShell(.search) } label: {
        Image(systemName: "magnifyingglass")
          .font(.body.weight(.medium))
          .frame(width: 48, height: Constants.floatingButtonSize)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel("Search chats")
      Button { presentFromShell(.settings) } label: {
        Image(systemName: "gearshape")
          .font(.body.weight(.medium))
          .frame(width: 48, height: Constants.floatingButtonSize)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel("Settings")
    }
    .foregroundStyle(.primary)
    .glassEffect(.regular.interactive(), in: Capsule())
    .clipShape(Capsule())
  }

  /// The sidebar's primary action starts a fresh Chat conversation.
  private var newChatButton: some View {
    Button {
      model.mode = .chat
      navigate(.newConversation)
    } label: {
      newChatLabel
        .foregroundStyle(.white)
        .glassEffect(.regular.tint(Color.alightAccent).interactive(), in: Capsule())
        .contentShape(Capsule())
        .expandedTapArea(Constants.floatingButtonTapOutset)
    }
    .buttonStyle(.plain)
    .accessibilityLabel("New chat")
  }

  private var newChatLabel: some View {
    Label(isFullWindow ? "New" : "New chat", systemImage: "square.and.pencil")
      .font(.body.weight(.semibold))
      .padding(.horizontal, 18)
      .frame(minHeight: Constants.floatingButtonSize)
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

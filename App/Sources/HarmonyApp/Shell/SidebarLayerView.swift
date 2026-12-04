import HarmonyClient
import HarmonyCore
import AlightUIOutsiderUI
import SwiftUI

#if os(iOS)
  import UIKit
#endif

/// The sidebar: the four top-level destinations, the conversations in a
/// folding Pinned group and in Chats, and the floating bottom controls for a
/// new chat, search and settings.
struct SidebarLayerView: View {
  /// Asks the shell to show something once the sidebar has closed.
  var navigate: (PendingNavigation) -> Void
  /// Asks the shell to show something behind the sidebar, leaving it open.
  var show: (PendingNavigation) -> Void
  @Environment(BrowserStore.self) private var browser: BrowserStore?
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
  @State private var recentsShown = 50

  var body: some View {
    ScrollView {
      VStack(spacing: 10) {
        if !Platform.isTouchDevice {
          SidebarHeaderView(
            // Switching between Chat and Work keeps the sidebar open, so the
            // new mode's conversations can be picked straight away.
            onSwitch: { show(.newConversation) })
        }
        // The touch sidebar leads with the same four sections as the tab
        // bar; its first section title brings its own space above it, as it
        // does between Pinned and Chats.
        VStack(spacing: 0) {
          pages
          conversations
        }
      }
      .padding(.horizontal, 18)
      .padding(.top, topInset)
    }
    .scrollIndicators(.hidden)
    // The system's soft edge: rows blur away under the buttons, as in
    // Apple's and Claude's sidebars. The bar also keeps the last rows
    // scrollable clear of the buttons.
    .scrollEdgeEffectStyle(.soft, for: .bottom)
    .switchesSpaces(browser)
    .safeAreaBar(edge: .bottom) {
      VStack(spacing: 0) {
        if let browser { SpaceSwitcher(browser: browser) }
        bottomArea
      }
    }
    // No outer safe area at all, the keyboard's included: the page's
    // keyboard stays up while the sidebar is open, and neither the list's
    // edge nor the buttons may move with it. The top and the buttons are
    // placed by hand, from the window's own insets; the bar's own inset
    // still applies inside.
    .ignoresSafeArea()
  }

  // MARK: Conversations

  @ViewBuilder
  private var conversations: some View {
    let sections = model.list.sections
    // Every conversation the account has, chats and work alike, on every
    // device: the list model already pages them all in, newest first.
    let pinned = sections.pinned
    let recent = sections.recent
    VStack(alignment: .leading, spacing: 4) {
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
      if !recent.isEmpty {
        SidebarSectionTitle(title: Platform.isTouchDevice ? "Chats" : "Recents")
        let shown = Array(recent.prefix(recentsShown))
        ForEach(shown) { conversation in
          row(conversation)
        }
        if !model.list.isLoadingMore && (recentsShown < recent.count || model.list.hasMoreConversations) {
          Button {
            if recentsShown < recent.count {
              recentsShown += 50
            } else {
              model.list.loadMoreConversations()
            }
          } label: {
            Text("Load more")
              .font(.subheadline)
              .foregroundStyle(.secondary)
              .padding(.horizontal, 10)
              .frame(maxWidth: .infinity, minHeight: AlightMetrics.minimumTapTarget, alignment: .leading)
              .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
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
      showsKindIcon: pinned,
      onSelect: {
        navigate(.conversation(id: conversation.conversation, project: conversation.project, kind: conversation.kind))
      }
    )
    .warmsConversation(conversation.conversation)
  }

  // MARK: Pages

  /// The sidebar shortcuts on touch devices: Home recaps existing chats, AlightBot starts the
  /// assistant, Codex opens computer work and More holds every secondary
  /// surface. The Mac's sidebar remains its complete navigation.
  private var pages: some View {
    VStack(alignment: .leading, spacing: 3) {
      if Platform.isTouchDevice {
        navButton(title: "Home", icon: "house") {
          model.mode = .chat
          navigate(.newConversation)
        }
        navButton(title: "Work", icon: "chevron.left.forwardslash.chevron.right") {
          model.mode = .work
          navigate(.page(.work))
        }
        navButton(title: "More", icon: "circle.grid.2x2") { navigate(.page(.more)) }
      } else {
        navButton(title: "Projects", icon: "folder") { navigate(.page(.projects)) }
        navButton(title: "Library", icon: "books.vertical") { navigate(.page(.library)) }
        navButton(title: "Apps", icon: "square.grid.2x2") { navigate(.page(.apps)) }
        navButton(title: "Paper", icon: "doc.richtext") { navigate(.page(.paper)) }
        navButton(title: "Images", icon: "photo.on.rectangle") { navigate(.page(.images)) }
      }
    }
  }

  private func navButton(title: String, icon: String, action: @escaping () -> Void) -> some View {
    HStack(spacing: 16) {
      Image(systemName: icon)
        .font(Platform.isTouchDevice ? .title3 : .body)
        .frame(width: 27, alignment: .leading)
      Text(title)
        .lineLimit(1)
      Spacer()
    }
    .font(Platform.isTouchDevice ? .title3 : .body)
    .foregroundStyle(.primary)
    .padding(.horizontal, 6)
    .frame(minHeight: Platform.isTouchDevice ? 50 : AlightMetrics.minimumTapTarget)
    .contentShape(Rectangle())
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(title)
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
      return max(0, composerMetrics.rowCenter - 24)
    #else
      return 12
    #endif
  }

  /// Search and settings in one floating capsule, at standard 48pt liquid-glass size.
  private var quickControls: some View {
    HStack(spacing: 0) {
      Button { presentFromShell(.search) } label: {
        Image(systemName: "magnifyingglass")
          .font(.title3.weight(.medium))
          .frame(width: 50, height: 48)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel("Search chats")
      Button { presentFromShell(.settings) } label: {
        Image(systemName: "gearshape")
          .font(.title3.weight(.medium))
          .frame(width: 50, height: 48)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel("Settings")
    }
    .foregroundStyle(.primary)
    .alightSurface(.glass(interactive: true), in: Capsule())
    .clipShape(Capsule())
  }

  /// The new-chat button: labeled and capsule-shaped at standard 48pt liquid-glass size.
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
      .frame(height: 48)
      .glassPrimaryCapsule()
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

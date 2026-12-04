import HarmonyClient
import HarmonyCore
import AlightUIOutsiderUI
import SwiftUI

/// What the main surface shows for the app's route, with the connection banner on top.
struct MainContentSurfaceView: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    content
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .alightSurface(.page)
      .overlay(alignment: .top) {
        ConnectionBanner()
          .allowsHitTesting(model.list.failure != nil)
      }
      // Direct surface changes (a More card, a Home row, a tab root) glide
      // rather than hard-cut. Sidebar navigation commits in a transaction
      // with animations disabled, so its deliberate no-animation behavior is
      // unchanged.
      .transition(.move(edge: .trailing).combined(with: .opacity))
      .animation(.snappy(duration: 0.24), value: model.route)
  }

  @ViewBuilder
  private var content: some View {
    if Platform.isTouchDevice {
      // The native Alight tab bar navigation; it sits inside the surface so it
      // slides away with the page when the sidebar opens.
      TouchTabView()
    } else {
      RoutedSurfaceContent(route: model.route)
    }
  }
}

/// What a route points at: the page or conversation the surface shows,
/// shared by the Mac's surface and the live tab's content on touch devices.
struct RoutedSurfaceContent: View {
  /// What to show: the app's route on the Mac, a tab's own route on touch.
  let route: AppRoute?
  @Environment(AppModel.self) private var model

  @ViewBuilder
  var body: some View {
    switch route {
    case .conversation(let id, let project):
      // Identity is pinned to the conversation id: streaming and later syncs
      // of the same conversation reuse this view (scroll position, focus and
      // composer draft survive), while another conversation gets a fresh one.
      // A stack gives the chat its system navigation bar.
      NavigationStack {
        ChatScreen(conversation: id, project: project)
      }
      .id(id)
    case .bot:
      NavigationStack {
        ChatScreen(conversation: BotRecord.chatConversationID)
      }
      .id(model.user.id)
    case .customize:
      SettingsView { model.select(.more) }
    case .overview:
      HomeOverviewView()
    case .home:
      NavigationStack {
        HomeView()
      }
      .id(model.homeVisit)
    case .projects:
      ProjectsScreen()
    case .work:
      WorkScreen()
    case .library:
      LibraryScreen()
    case .images:
      ImagesScreen()
    case .plugin(let id):
      if let app = model.pinnedPlugin(id) {
        NavigationStack { WasmAppScreen(appID: app.id, name: app.name).pageSidebarToolbar() }
      } else {
        MoreScreen()
      }
    case .apps:
      AppsScreen()
    case .paper:
      PaperScreen(navigation: model.paperNavigation)
    case .memory:
      MemoryScreen()
    case .more:
      MoreScreen()
    case nil:
      ChatLoadingView()
    }
  }
}

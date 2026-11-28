import HarmonyClient
import HarmonyCore
import HarmonyUI
import SwiftUI

/// What the main surface shows for the app's route, with the connection banner on top.
struct MainContentSurfaceView: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    content
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(Color.harmonySystemBackground)
      .overlay(alignment: .top) {
        ConnectionBanner()
          .allowsHitTesting(model.list.failure != nil)
      }
      .transition(.identity)
  }

  @ViewBuilder
  private var content: some View {
    if Platform.isTouchDevice {
      // The native tab bar navigation; it sits inside the surface so it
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
    case .apps:
      AppsScreen()
    case .paper:
      PaperScreen(navigation: model.paperNavigation)
    case nil:
      ChatLoadingView()
    }
  }
}

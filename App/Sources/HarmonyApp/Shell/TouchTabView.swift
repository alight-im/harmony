import AlightUIOutsiderUI
import HarmonyCore
import HarmonyClient
import SwiftUI

/// Harmony’s touch destinations, with the shared lens strip sliding alongside the page.
struct TouchTabView: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    AlightTabView(selection: selection) {
      ForEach(model.visibleTabs, id: \.self) { tab in
        Tab(value: tab) {
          content(tab)
            .alightNativeTabItemColor()
            #if os(iOS)
              .toolbarBackgroundVisibility(model.route == .overview ? .hidden : .automatic, for: .tabBar)
            #endif
        } label: {
          Label {
            Text(tab.title)
          } icon: {
            if tab == .home {
              homeIcon
            } else {
              Image(systemName: tab.systemImage)
                .environment(\.symbolVariants, model.selectedTab == tab ? .fill : .none)
            }
          }
          .labelStyle(.iconOnly)
        }
      }
    }
  }

  /// Template images give UIKit a tab item it can refract through its native selection lens.
  @ViewBuilder private var homeIcon: some View {
    #if os(iOS)
      Image(uiImage: model.selectedTab == .home ? Self.filledHome : Self.outlinedHome)
    #else
      Image(systemName: "house")
    #endif
  }

  #if os(iOS)
    private static let filledHome = homeImage(selected: true)
    private static let outlinedHome = homeImage(selected: false)

    private static func homeImage(selected: Bool) -> UIImage {
      let glyph = HomeTabGlyph()
      let renderer = UIGraphicsImageRenderer(size: CGSize(width: 20, height: 20))
      return renderer.image { context in
        let path = glyph.path(in: CGRect(x: 0, y: 0, width: 20, height: 20)).cgPath
        context.cgContext.addPath(path)
        context.cgContext.setLineWidth(1.6)
        context.cgContext.setLineJoin(.round)
        context.cgContext.drawPath(using: selected ? .fill : .stroke)
      }.withRenderingMode(.alwaysTemplate)
    }
  #endif

  /// The bar's selection: the route's tab to read, ``AppModel/select(_:)``
  /// to set, so a tap does exactly what tapping the section meant before.
  private var selection: Binding<HarmonyTab> {
    Binding(get: { model.selectedTab }, set: { model.select($0) })
  }

  /// What a tab shows: its own route (``AppModel/route(for:)``), kept
  /// loaded while another tab is up, so coming back finds the page,
  /// conversation, scroll position and draft as they were. The bar shows
  /// only the selected tab's page, so its composer is the only one in the
  /// window.
  private func content(_ tab: HarmonyTab) -> some View {
    RoutedSurfaceContent(route: model.route(for: tab))
  }
}

/// A rounded home silhouette with an open doorway, drawn on a 20-point grid.
private struct HomeTabGlyph: Shape {
  func path(in rect: CGRect) -> Path {
    var path = Path()
    path.move(to: CGPoint(x: 1, y: 8))
    path.addQuadCurve(to: CGPoint(x: 2, y: 6.4), control: CGPoint(x: 1, y: 7))
    path.addLine(to: CGPoint(x: 8.5, y: 1.1))
    path.addQuadCurve(to: CGPoint(x: 11.5, y: 1.1), control: CGPoint(x: 10, y: 0))
    path.addLine(to: CGPoint(x: 18, y: 6.4))
    path.addQuadCurve(to: CGPoint(x: 19, y: 8), control: CGPoint(x: 19, y: 7))
    path.addLine(to: CGPoint(x: 19, y: 17.8))
    path.addQuadCurve(to: CGPoint(x: 17.3, y: 19.5), control: CGPoint(x: 19, y: 19.5))
    path.addLine(to: CGPoint(x: 12.5, y: 19.5))
    path.addLine(to: CGPoint(x: 12.5, y: 15))
    path.addQuadCurve(to: CGPoint(x: 7.5, y: 15), control: CGPoint(x: 10, y: 10))
    path.addLine(to: CGPoint(x: 7.5, y: 19.5))
    path.addLine(to: CGPoint(x: 2.7, y: 19.5))
    path.addQuadCurve(to: CGPoint(x: 1, y: 17.8), control: CGPoint(x: 1, y: 19.5))
    path.closeSubpath()
    return path.applying(CGAffineTransform(scaleX: rect.width / 20, y: rect.height / 20))
  }
}

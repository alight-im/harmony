import AlightUIOutsiderUI
import HarmonyCore
import HarmonyClient
import SwiftUI

/// Harmony’s touch destinations, with the shared lens strip sliding alongside the page.
struct TouchTabView: View {
  @Environment(AppModel.self) private var model

  @Environment(DockedComposerMetrics.self) private var metrics

  var body: some View {
    GeometryReader { container in
      let inset = max(0, metrics.resolvedBottomInset - 14 - container.safeAreaInsets.bottom)
      let visible = !KeyboardVisibility.shared.isUp
      VStack(spacing: 0) {
        tabPages.frame(maxWidth: .infinity, maxHeight: .infinity)
        if visible && !scrollsUnderDock {
          Color.clear.frame(height: 52 + inset)
        }
      }
      .overlay(alignment: .bottom) {
        if visible { lensStrip.padding(.bottom, inset) }
      }
    }
  }

  private var scrollsUnderDock: Bool {
    if case .conversation = model.route { return true }
    return false
  }

  private var tabPages: some View {
    TabView(selection: selection) {
      ForEach(model.visibleTabs, id: \.self) { tab in
        Tab(tab.title, systemImage: tab.systemImage, value: tab) {
          content(tab)
            #if os(iOS)
              .toolbarVisibility(.hidden, for: .tabBar)
            #endif
        }
      }
    }
  }

  private var lensStrip: some View {
    AlightLensTabBar(model.visibleTabs, selection: selection, title: \.title, bottomExtension: metrics.resolvedBottomInset,
      showsRestingBlur: false) { tab, selected in
        if tab == .home {
          if selected {
            HomeTabGlyph().fill().frame(width: 19, height: 18)
          } else {
            HomeTabGlyph().stroke(style: StrokeStyle(lineWidth: 1.8, lineJoin: .round))
              .frame(width: 19, height: 18)
          }
        } else {
          Image(systemName: tab.systemImage)
        }
      }
      .onGeometryChange(for: CGFloat?.self) { proxy in
        metrics.windowHeight.map { $0 - proxy.frame(in: .global).minY }
      } action: { distance in
        if let distance, distance > 0 { FloatingTabBarGeometry.shared.record(platterTopFromBottom: distance) }
      }
  }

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

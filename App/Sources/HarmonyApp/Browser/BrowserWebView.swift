import SwiftUI

#if os(iOS)
/// Keeps the page alive when the tab leaves the visible hierarchy.
struct BrowserWebView: UIViewRepresentable {
  let controller: any PageRenderer

  func makeUIView(context: Context) -> PageView {
    controller.pageView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    return controller.pageView
  }

  func updateUIView(_ view: PageView, context: Context) {
    if view.autoresizingMask != [.flexibleWidth, .flexibleHeight] {
      view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    }
  }
}
#else
/// Embeds the renderer in the desktop host.
struct BrowserWebView: NSViewRepresentable {
  let controller: any PageRenderer

  func makeNSView(context: Context) -> PageView {
    controller.pageView.autoresizingMask = [.width, .height]
    return controller.pageView
  }

  func updateNSView(_ view: PageView, context: Context) {
    if view.autoresizingMask != [.width, .height] { view.autoresizingMask = [.width, .height] }
  }
}
#endif

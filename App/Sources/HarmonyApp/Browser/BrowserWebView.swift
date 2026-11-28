import SwiftUI
import WebKit

#if os(iOS)
  /// Embeds a tab controller's persistent `WKWebView`.
  struct BrowserWebView: UIViewRepresentable {
    let controller: BrowserTabController

    func makeUIView(context: Context) -> WKWebView {
      controller.webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
      return controller.webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {}
  }
#else
  /// Embeds a tab controller's persistent `WKWebView`.
  struct BrowserWebView: NSViewRepresentable {
    let controller: BrowserTabController

    func makeNSView(context: Context) -> WKWebView {
      controller.webView.autoresizingMask = [.width, .height]
      return controller.webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {}
  }
#endif

import SwiftUI
import WebKit

/// Puts the hidden web view in the window, one point square and almost transparent, to compare with it detached.
#if os(iOS)
  struct WebViewAnchor: UIViewRepresentable {
    let webView: WKWebView

    func makeUIView(context: Context) -> UIView {
      let view = UIView(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
      webView.frame = view.bounds
      webView.alpha = 0.01
      view.addSubview(webView)
      return view
    }

    func updateUIView(_ view: UIView, context: Context) {}

    static func dismantleUIView(_ view: UIView, coordinator: ()) {
      view.subviews.forEach { $0.removeFromSuperview() }
    }
  }
#else
  struct WebViewAnchor: NSViewRepresentable {
    let webView: WKWebView

    func makeNSView(context: Context) -> NSView {
      let view = NSView(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
      webView.frame = view.bounds
      webView.alphaValue = 0.01
      view.addSubview(webView)
      return view
    }

    func updateNSView(_ view: NSView, context: Context) {}

    static func dismantleNSView(_ view: NSView, coordinator: ()) {
      view.subviews.forEach { $0.removeFromSuperview() }
    }
  }
#endif

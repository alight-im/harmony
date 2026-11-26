import WebKit

/// Hears the hidden web view's load failures and a crash of its web content
/// process, which the page itself can never report, and hands them to the
/// host as the app's failure.
@MainActor
final class WasmAppNavigation: NSObject, WKNavigationDelegate {
  weak var host: WasmAppHost?

  func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
    host?.fail("The app's page did not load: \(error.localizedDescription)")
  }

  func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
    host?.fail("The app's page failed: \(error.localizedDescription)")
  }

  func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
    host?.fail("The app's web process stopped.")
  }
}

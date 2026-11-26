import WebKit

/// Forwards the page's messages to the host without the content controller keeping the host alive.
@MainActor
final class WasmAppRelay: NSObject, WKScriptMessageHandler {
  weak var host: WasmAppHost?

  func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
    host?.pageSaid(message.body)
  }
}

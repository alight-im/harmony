import Foundation
import WebKit

/// Serves `host.html` and the App's modules (from its downloaded `.hsr`) from one origin, so the page can stream-compile the module.
@MainActor
final class WasmAppSchemeHandler: NSObject, WKURLSchemeHandler {
  static let scheme = "harmony-app"
  private let module: Data
  private let helper: Data?

  init(module: Data, helper: Data?) {
    self.module = module
    self.helper = helper
  }

  func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) {
    guard let url = task.request.url else { return }
    let data: Data
    let type: String
    switch url.lastPathComponent {
    case "host.html":
      guard let page = Bundle.module.url(forResource: "host", withExtension: "html") else {
        task.didFailWithError(URLError(.fileDoesNotExist))
        return
      }
      do {
        data = try Data(contentsOf: page)
      } catch {
        task.didFailWithError(error)
        return
      }
      type = "text/html"
    case "app.wasm":
      data = module
      type = "application/wasm"
    case "helper.wasm":
      guard let helper else {
        task.didReceive(HTTPURLResponse(url: url, statusCode: 404, httpVersion: "HTTP/1.1", headerFields: nil)!)
        task.didFinish()
        return
      }
      data = helper
      type = "application/wasm"
    default:
      task.didFailWithError(URLError(.fileDoesNotExist))
      return
    }
    task.didReceive(
      HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": type, "Content-Length": "\(data.count)"])!)
    task.didReceive(data)
    task.didFinish()
  }

  func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) {}
}

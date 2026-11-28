import Foundation
import Observation
import WebKit

/// The live WebKit renderer of one browser tab.
///
/// The controller owns the `WKWebView` for the tab's whole lifetime. SwiftUI
/// only embeds that view; destroying or recreating the representable therefore
/// never destroys navigation history, scroll position, media state or page state.
@MainActor
@Observable
final class BrowserTabController: NSObject, WKNavigationDelegate, WKUIDelegate {
  /// Whether a navigation is in flight.
  private(set) var isLoading = false
  /// Whether the renderer failed or its process ended; the page is replaced
  /// inline by a recovery surface while this is set.
  private(set) var failure: String?
  private(set) var canGoBack = false
  private(set) var canGoForward = false
  private(set) var estimatedProgress: Double = 0

  /// The tab's id in ``BrowserStore``.
  let tab: String
  /// The store that hears durable navigation changes. Weak because the store
  /// owns this controller in its controller cache.
  weak var store: BrowserStore?

  @ObservationIgnored let webView: WKWebView
  @ObservationIgnored private var requestedURL: String

  init(tab: String, initialURL: String) {
    self.tab = tab
    requestedURL = initialURL
    let configuration = WKWebViewConfiguration()
    configuration.preferences.inactiveSchedulingPolicy = .none
    webView = WKWebView(frame: .zero, configuration: configuration)
    super.init()
    webView.navigationDelegate = self
    webView.uiDelegate = self
    webView.allowsBackForwardNavigationGestures = true
    load(initialURL)
  }

  /// Loads `url`, unless the renderer is already there.
  func load(_ urlString: String) {
    guard urlString != webView.url?.absoluteString || failure != nil else { return }
    requestedURL = urlString
    guard let url = URL(string: urlString) else {
      failure = "The address is not valid: \(urlString)"
      return
    }
    failure = nil
    isLoading = true
    webView.load(URLRequest(url: url))
  }

  func goBack() {
    guard webView.canGoBack else { return }
    failure = nil
    webView.goBack()
  }

  func goForward() {
    guard webView.canGoForward else { return }
    failure = nil
    webView.goForward()
  }

  func reload() {
    failure = nil
    if webView.url == nil, let url = URL(string: requestedURL) {
      webView.load(URLRequest(url: url))
    } else {
      webView.reload()
    }
  }

  // MARK: WKNavigationDelegate

  func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
    isLoading = true
    failure = nil
    updateNavigationState()
  }

  func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
    if let url = webView.url?.absoluteString {
      requestedURL = url
      store?.tab(tab, didCommitURL: url)
    }
    updateNavigationState()
  }

  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    isLoading = false
    estimatedProgress = 1
    if let title = webView.title { store?.tab(tab, didReceiveTitle: title) }
    if let url = webView.url?.absoluteString {
      requestedURL = url
      store?.tab(tab, didCommitURL: url)
    }
    updateNavigationState()
  }

  func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
    failNavigation(with: error)
  }

  func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
    failNavigation(with: error)
  }

  func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
    isLoading = false
    failure = "The page’s renderer stopped. Reloading keeps the tab and its address."
    updateNavigationState()
  }

  // MARK: WKUIDelegate

  func webView(
    _ webView: WKWebView,
    createWebViewWith configuration: WKWebViewConfiguration,
    for navigationAction: WKNavigationAction,
    windowFeatures: WKWindowFeatures
  ) -> WKWebView? {
    // Safari opens target=_blank in a tab. Until the session layer owns a
    // richer window model, the page opens in this tab rather than vanishing.
    if let url = navigationAction.request.url { load(url.absoluteString) }
    return nil
  }

  private func failNavigation(with error: any Error) {
    isLoading = false
    updateNavigationState()
    if let urlError = error as? URLError, urlError.code == .cancelled { return }
    failure = "The page could not load: \(error.localizedDescription)"
  }

  private func updateNavigationState() {
    canGoBack = webView.canGoBack
    canGoForward = webView.canGoForward
    estimatedProgress = webView.estimatedProgress
  }
}

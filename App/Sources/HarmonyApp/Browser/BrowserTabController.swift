import Foundation
import HarmonyCore
import Logging
import Observation
import WebKit

/// The live WebKit renderer of one browser tab.
///
/// The controller owns the `WKWebView` for the tab's whole lifetime. SwiftUI
/// only embeds that view; destroying or recreating the representable therefore
/// never destroys navigation history, scroll position, media state or page state.
@MainActor
@Observable
final class BrowserTabController: NSObject, PageRenderer, WKNavigationDelegate, WKUIDelegate {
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

  @ObservationIgnored private let webView: WKWebView
  var pageView: PageView { webView }
  var address: String? { webView.url?.absoluteString }

  func detach() {
    store = nil
    webView.navigationDelegate = nil
    webView.uiDelegate = nil
    webView.stopLoading()
    webView.removeFromSuperview()
  }

  @ObservationIgnored private var requestedURL: String

  let profile: String
  private let signInHost: String?

  init(tab: String, initialURL: String, profile: String = "", dataStore: WKWebsiteDataStore = .default(), signInHost: String? = nil) {
    self.profile = profile
    self.signInHost = signInHost
    self.tab = tab
    requestedURL = initialURL
    let configuration = WKWebViewConfiguration()
    configuration.websiteDataStore = dataStore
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
    guard BrowserAddress.permits(urlString), !BrowserAddress.internalPage(urlString), let url = URL(string: urlString) else {
      failure = "The address is not valid: \(urlString)"
      return
    }
    failure = nil
    isLoading = true
    webView.load(URLRequest(url: url))
  }

  func synchronize(_ address: String) {
    if address != requestedURL { load(address) }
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

  func evaluate(_ source: String) async throws -> String {
    guard signInHost == nil else { throw BrowserFailure.signInPageScript }
    let result = try await webView.evaluateJavaScript(source, in: nil,
      contentWorld: WKContentWorld.world(name: "HarmonyAgent"))
    return result.map { String(describing: $0) } ?? "undefined"
  }

  // MARK: WKNavigationDelegate

  func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
    guard let signInHost else { return .allow }
    guard let url = navigationAction.request.url, Self.loginHost(url) == signInHost else {
      failure = "Sign-in is limited to the approved HTTPS site."
      return .cancel
    }
    return .allow
  }

  static func loginHost(_ url: URL) -> String? {
    guard url.scheme?.lowercased() == "https", url.user == nil, url.password == nil, (url.port ?? 443) == 443,
          let host = url.host?.lowercased(), !host.isEmpty else { return nil }
    return host
  }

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
    guard signInHost == nil else { return nil }
    if let url = navigationAction.request.url?.absoluteString, BrowserAddress.permits(url),
       !BrowserAddress.internalPage(url) {
      if let store, let space = store.space, store.current(space)?.id == tab {
        store.open(url, in: space)
      } else if store == nil { load(url) }
    }
    return nil
  }

  private func failNavigation(with error: any Error) {
    isLoading = false
    updateNavigationState()
    if let urlError = error as? URLError, urlError.code == .cancelled { return }
    Logger(label: "harmony.browser").notice("page not loaded", metadata: ["error": "\((error as NSError).domain) \((error as NSError).code)"])
    failure = Self.loadFailure(error)
  }

  /// Why a page did not load, and what to do about it. The log names only
  /// the error's domain and code: its text can hold the page's address.
  private static func loadFailure(_ error: any Error) -> String {
    switch (error as? URLError)?.code {
    case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed:
      "This device is offline. Check the connection, then reload the page."
    case .timedOut:
      "The site took too long to answer. Reload the page to try again."
    case .cannotFindHost, .dnsLookupFailed:
      "No site has this address. Check it for a typing mistake."
    case .cannotConnectToHost:
      "The site is not answering. Try again later."
    case .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate,
         .serverCertificateHasUnknownRoot, .serverCertificateNotYetValid:
      "The site’s connection is not secure, so the page was not opened."
    default:
      "The page could not load. Reload it to try again."
    }
  }

  private func updateNavigationState() {
    canGoBack = webView.canGoBack
    canGoForward = webView.canGoForward
    estimatedProgress = webView.estimatedProgress
  }
}

import Foundation
#if os(iOS)
import UIKit
typealias PageView = UIView
#else
import AppKit
typealias PageView = NSView
#endif

/// The shell owns tab identity and profile selection. Renderers own the current document.
@MainActor
protocol PageRenderer: AnyObject {
  var profile: String { get }
  var pageView: PageView { get }
  var address: String? { get }
  var isLoading: Bool { get }
  var failure: String? { get }
  var canGoBack: Bool { get }
  var canGoForward: Bool { get }
  func load(_ address: String)
  func synchronize(_ address: String)
  func goBack()
  func goForward()
  func reload()
  func evaluate(_ source: String) async throws -> String
  func detach()
}

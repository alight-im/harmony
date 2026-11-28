/// The browser's internal page addresses.
///
/// Internal pages live in the same tab model as web pages, so settings and
/// the start page navigate and close exactly like pages.
enum BrowserInternalPage {
  /// The start page a new tab opens on.
  static let newTab = "harmony://newtab"
  /// The account and app settings page.
  static let settings = "harmony://settings"

  /// Whether `url` is internal to Harmony rather than the web.
  static func isInternal(_ url: String) -> Bool {
    url.lowercased().hasPrefix("harmony://")
  }

  /// The title a tab shows before a page supplies one.
  static func title(for url: String) -> String {
    switch url.lowercased() {
    case newTab: "New Tab"
    case settings: "Settings"
    default: "New Tab"
    }
  }
}

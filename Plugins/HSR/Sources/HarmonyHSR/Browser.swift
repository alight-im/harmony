extension HSR {
  /// Browser access through the active Harmony window's permission controls.
  public static var browser: HSRBrowser { HSRBrowser() }
}

/// Commands target a window identified in Harmony's browser settings.
public struct HSRBrowser: Sendable {
  /// Runs one browser command with the same arguments as the Harmony CLI.
  public func run(window: String, arguments: [String]) throws -> String {
    try HSRRemoteCall.call(plugin: "HSR", operation: "browser.run", request: [window] + arguments, as: String.self)
  }

  /// Lists the open tabs of the active space.
  public func tabs(window: String) throws -> String {
    try run(window: window, arguments: ["tabs"])
  }

  /// Opens a web address in a new tab.
  public func open(_ address: String, window: String) throws -> String {
    try run(window: window, arguments: ["open", address])
  }

  /// Asks the user to sign in on an isolated surface. The return value contains no credential.
  public func requestSignIn(tab: String, window: String) throws -> String {
    try run(window: window, arguments: ["signin", tab])
  }

  /// Runs a user-supplied expression in the tab's isolated agent world.
  public func evaluate(_ expression: String, tab: String, window: String) throws -> String {
    try run(window: window, arguments: ["eval", tab, expression])
  }
}

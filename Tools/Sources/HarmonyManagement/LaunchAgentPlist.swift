import Foundation

/// A launch agent's property list, bundled in the app at
/// `Contents/Library/LaunchAgents/<label>.plist` for `SMAppService.agent`.
public struct LaunchAgentPlist: Encodable, Sendable {
  /// The agent's launchd label, also its file name.
  public var label: String
  /// The program, relative to the app bundle (`Contents/MacOS/<name>`).
  public var bundleProgram: String
  /// The app the agent belongs to, as System Settings shows it.
  public var associatedBundleIdentifiers: [String]
  public var runAtLoad = true
  public var keepAlive = true

  public init(label: String, bundleProgram: String, associatedBundleIdentifiers: [String]) {
    self.label = label
    self.bundleProgram = bundleProgram
    self.associatedBundleIdentifiers = associatedBundleIdentifiers
  }

  enum CodingKeys: String, CodingKey {
    case label = "Label"
    case bundleProgram = "BundleProgram"
    case associatedBundleIdentifiers = "AssociatedBundleIdentifiers"
    case runAtLoad = "RunAtLoad"
    case keepAlive = "KeepAlive"
  }

  /// The file name: `<label>.plist`.
  public var fileName: String { "\(label).plist" }

  /// The property list as XML.
  public func xmlData() throws -> Data {
    let encoder = PropertyListEncoder()
    encoder.outputFormat = .xml
    return try encoder.encode(self)
  }
}

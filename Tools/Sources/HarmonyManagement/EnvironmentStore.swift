import Foundation

/// Reads and writes the saved settings file.
public struct EnvironmentStore: Sendable {
  /// The env file.
  public let url: URL

  /// Creates a store over `url`.
  public init(url: URL) {
    self.url = url
  }

  /// The saved settings; empty when the file does not exist.
  public func load() throws -> EnvironmentSettings {
    guard FileManager.default.fileExists(atPath: url.path) else { return EnvironmentSettings() }
    return EnvironmentSettings(parsing: try String(contentsOf: url, encoding: .utf8))
  }

  /// Replaces the file with `settings`, readable by the user only.
  public func save(_ settings: EnvironmentSettings) throws {
    try FileManager.default.createDirectory(
      at: url.deletingLastPathComponent(),
      withIntermediateDirectories: true,
      attributes: [.posixPermissions: 0o700]
    )
    let temporary = url.appendingPathExtension("tmp")
    try FileManager.default.removeItemIfPresent(at: temporary)
    guard
      FileManager.default.createFile(
        atPath: temporary.path,
        contents: Data(settings.serialized.utf8),
        attributes: [.posixPermissions: 0o600]
      )
    else {
      throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: temporary.path])
    }
    // On Linux, replacing needs a file to replace.
    if FileManager.default.fileExists(atPath: url.path) {
      _ = try FileManager.default.replaceItemAt(url, withItemAt: temporary)
    } else {
      try FileManager.default.moveItem(at: temporary, to: url)
    }
  }

  /// Sets `key` to `value` and saves.
  public func set(_ key: String, to value: String) throws {
    guard EnvironmentSettings.isValidName(key) else { throw ToolError.invalidVariableName(key) }
    var settings = try load()
    settings.values[key] = value
    try save(settings)
  }

  /// Removes `key` and saves; throws when it was not set.
  public func unset(_ key: String) throws {
    var settings = try load()
    guard settings.values.removeValue(forKey: key) != nil else { throw ToolError.variableNotSet(key) }
    try save(settings)
  }
}

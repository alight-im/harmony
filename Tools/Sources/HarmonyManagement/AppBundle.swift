import Foundation

/// Lays out a Mac `.app` bundle from a built executable.
///
/// ```
/// Name.app/Contents/Info.plist
///                  /MacOS/<executable>
///                  /Resources/<resource bundles>
/// ```
public struct AppBundle: Sendable {
  /// What goes in `Info.plist`.
  public var info: InfoPlist

  /// Creates a bundle description.
  public init(info: InfoPlist) {
    self.info = info
  }

  /// The bundle's directory name.
  public var directoryName: String { "\(info.name).app" }

  /// Writes the bundle into `directory`, replacing an existing one, and
  /// returns its URL. `resources` are copied into `Contents/Resources`,
  /// `helpers` (more executables) into `Contents/MacOS`, and `launchAgents`
  /// into `Contents/Library/LaunchAgents`.
  public func assemble(
    executable: URL, resources: [URL] = [], helpers: [URL] = [], launchAgents: [LaunchAgentPlist] = [],
    in directory: URL
  ) throws -> URL {
    let fileManager = FileManager.default
    let bundle = directory.appending(path: directoryName, directoryHint: .isDirectory)
    let contents = bundle.appending(path: "Contents", directoryHint: .isDirectory)
    let macOS = contents.appending(path: "MacOS", directoryHint: .isDirectory)
    let resourcesDirectory = contents.appending(path: "Resources", directoryHint: .isDirectory)

    try fileManager.removeItemIfPresent(at: bundle)
    try fileManager.createDirectory(at: macOS, withIntermediateDirectories: true)
    try fileManager.createDirectory(at: resourcesDirectory, withIntermediateDirectories: true)

    let installed = macOS.appending(path: info.executable, directoryHint: .notDirectory)
    try fileManager.copyItem(at: executable, to: installed)
    try fileManager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: installed.path)
    try info.xmlData().write(to: contents.appending(path: "Info.plist", directoryHint: .notDirectory))
    for helper in helpers {
      let copied = macOS.appending(path: helper.lastPathComponent, directoryHint: .notDirectory)
      try fileManager.copyItem(at: helper, to: copied)
      try fileManager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: copied.path)
    }
    if !launchAgents.isEmpty {
      let agents = contents.appending(path: "Library/LaunchAgents", directoryHint: .isDirectory)
      try fileManager.createDirectory(at: agents, withIntermediateDirectories: true)
      for agent in launchAgents {
        try agent.xmlData().write(to: agents.appending(path: agent.fileName, directoryHint: .notDirectory))
      }
    }
    for resource in resources {
      try fileManager.copyItem(
        at: resource,
        to: resourcesDirectory.appending(path: resource.lastPathComponent, directoryHint: .inferFromPath)
      )
    }
    return bundle
  }
}

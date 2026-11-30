#if os(macOS) || os(Linux)
import Foundation
import HSRAppPackage

/// The Apps installed on this computer: the `.hsr` files in its plugins
/// folder, kept equal to the account's enabled Apps (PLUGIN_ARCHITECTURE.md,
/// Every device holds only its installed Apps). Their script interfaces are what this
/// computer's scripts can import and its tool discovery finds.
public enum HSRInstalledApps {
  /// Where they are: `HARMONY_HSR_PLUGIN_DIRECTORY` when set, else
  /// `~/.harmony/plugins`.
  public static var directories: [URL] {
    if let configured = ProcessInfo.processInfo.environment["HARMONY_HSR_PLUGIN_DIRECTORY"] {
      return [URL(filePath: configured, directoryHint: .isDirectory)]
    }
    return [
      URL(filePath: NSHomeDirectory(), directoryHint: .isDirectory)
        .appending(path: ".harmony/plugins", directoryHint: .isDirectory)
    ]
  }

  /// One installed App's script interface, with what the model reads about
  /// its App.
  public struct Interface: Sendable, Equatable {
    public var app: String
    public var name: String
    public var summary: String
    public var interface: HSRScriptInterface
    /// The executables its plugin runs as host processes (`HostTools`).
    public var hostTools: [String] = []
  }

  /// The script interfaces of the Apps installed in `directories`, by App
  /// id; Apps without one are left out.
  ///
  /// - Throws: When a `.hsr` there cannot be read or is invalid, naming it.
  public static func interfaces(in directories: [URL]) throws -> [Interface] {
    var found: [String: Interface] = [:]
    for file in try files(in: directories) {
      guard let interface = try interface(of: file), found[interface.app] == nil else { continue }
      found[interface.app] = interface
    }
    return found.values.sorted { $0.app < $1.app }
  }

  /// The `.hsr` files in `directories`, by name.
  public static func files(in directories: [URL]) throws -> [URL] {
    var files: [URL] = []
    for directory in directories where FileManager.default.fileExists(atPath: directory.path(percentEncoded: false)) {
      files += try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        .filter { $0.pathExtension == HSRAppPackage.fileExtension }
        .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }
    return files
  }

  /// The script interface of the App in `file`; nil when it has none.
  ///
  /// - Throws: When the file cannot be read or is invalid, naming it.
  public static func interface(of file: URL) throws -> Interface? {
    let package: HSRAppPackage
    do {
      package = try HSRPluginRegistry.read(file)
    } catch {
      throw HSRInstalledAppsError.unreadable(file.lastPathComponent, "\(error)")
    }
    return package.scriptInterface.map {
      Interface(
        app: package.id, name: package.name, summary: package.summary, interface: $0,
        hostTools: package.hostTools ?? [])
    }
  }
}

/// Why the installed Apps could not be read.
public enum HSRInstalledAppsError: Error, Equatable, Sendable, LocalizedError {
  case unreadable(String, String)

  public var errorDescription: String? {
    switch self {
    case .unreadable(let file, let reason): "The installed App \(file) could not be read: \(reason)"
    }
  }
}
#endif

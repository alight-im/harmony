#if os(macOS) || os(Linux)
import Foundation
import HarmonyLocations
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
      HarmonyLocations.state(in: HarmonyLocations.home)
        .appending(path: "plugins", directoryHint: .isDirectory)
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

  /// What reading the installed Apps found. An App that cannot be read is
  /// left out and named, and never takes the others away.
  public struct Reading: Sendable, Equatable {
    /// The script interfaces, by App id; Apps without one are left out.
    public private(set) var interfaces: [Interface] = []
    /// The files that could not be read, in the order they were met.
    public private(set) var unreadable: [HSRInstalledAppsError] = []

    public init() {}

    /// Adds what reading one file gave; the first file of an App counts.
    mutating func add(_ file: Result<Interface?, HSRInstalledAppsError>) {
      switch file {
      case .success(let interface):
        guard let interface, !interfaces.contains(where: { $0.app == interface.app }) else { return }
        let place = interfaces.firstIndex { interface.app < $0.app } ?? interfaces.endIndex
        interfaces.insert(interface, at: place)
      case .failure(let error): unreadable.append(error)
      }
    }
  }

  /// Reads the Apps installed in `directories`.
  ///
  /// - Throws: When a folder cannot be listed.
  public static func read(in directories: [URL]) throws -> Reading {
    var reading = Reading()
    for file in try files(in: directories) { reading.add(interface(of: file)) }
    return reading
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

  /// The script interface of the App in `file`, nil when it has none; a
  /// failure names the file and why it cannot be read or is invalid.
  static func interface(of file: URL) -> Result<Interface?, HSRInstalledAppsError> {
    do {
      let package = try HSRPluginRegistry.read(file)
      return .success(
        package.scriptInterface.map {
          Interface(
            app: package.id, name: package.name, summary: package.summary, interface: $0,
            hostTools: package.hostTools ?? [])
        })
    } catch let error as HSRAppPackageError {
      return .failure(.unreadable(file.lastPathComponent, error.errorDescription ?? "\(error)"))
    } catch {
      return .failure(.unreadable(file.lastPathComponent, "\(error)"))
    }
  }
}

/// Why an installed App could not be read.
public enum HSRInstalledAppsError: Error, Equatable, Sendable, LocalizedError {
  case unreadable(String, String)

  /// The name of the App's file.
  public var file: String {
    switch self {
    case .unreadable(let file, _): file
    }
  }

  public var errorDescription: String? {
    switch self {
    case .unreadable(let file, let reason): "The installed App \(file) could not be read: \(reason)"
    }
  }
}
#endif

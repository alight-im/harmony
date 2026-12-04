import Foundation

/// The directories and files harmony-server keeps under `~/.harmony`.
public struct HarmonyDirectories: Sendable, Equatable {
  /// The root directory, `~/.harmony` unless a test chooses another.
  public let root: URL

  /// Creates directories rooted at `root`.
  public init(root: URL) {
    self.root = root
  }

  /// `~/.harmony` for the current user.
  public static func standard(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> HarmonyDirectories {
    HarmonyDirectories(root: home.appending(path: ".harmony", directoryHint: .isDirectory))
  }

  /// The saved settings, in the format the C++ tool wrote.
  public var environmentFile: URL { root.appending(path: "server.env", directoryHint: .notDirectory) }
  /// Where logs live.
  public var logs: URL { root.appending(path: "logs", directoryHint: .isDirectory) }
  /// Where pid files live.
  public var run: URL { root.appending(path: "run", directoryHint: .isDirectory) }
  /// `harmonyd`'s combined standard output and error.
  public var serverLog: URL { logs.appending(path: "harmonyd.log", directoryHint: .notDirectory) }
  /// The pid of the running `harmonyd`.
  public var serverPidFile: URL { run.appending(path: "harmonyd.pid", directoryHint: .notDirectory) }
  /// The ssh destination (`login@peer`) of the box `harmony server` reaches,
  /// one line. The Lightsail box it named no longer exists.
  public var boxFile: URL { root.appending(path: "box", directoryHint: .notDirectory) }

  /// Creates the root, logs and run directories (private to the user).
  public func create() throws {
    for directory in [root, logs, run] {
      try FileManager.default.createDirectory(
        at: directory,
        withIntermediateDirectories: true,
        attributes: [.posixPermissions: 0o700]
      )
    }
  }
}

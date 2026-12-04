import Foundation

/// Where Harmony's sources and build products are on this machine.
public struct HarmonyWorkspace: Sendable, Equatable {
  /// The `harmony-swift` directory.
  public let root: URL

  /// Creates a workspace rooted at `root`.
  public init(root: URL) {
    self.root = root
  }

  /// `HARMONY_ROOT` when set, otherwise the checkout this tool was built from.
  public static func locate(
    environment: [String: String] = ProcessInfo.processInfo.environment,
    sourceFile: String = #filePath
  ) -> HarmonyWorkspace {
    if let path = environment["HARMONY_ROOT"], !path.isEmpty {
      return HarmonyWorkspace(root: URL(fileURLWithPath: path, isDirectory: true))
    }
    // Tools/Sources/HarmonyManagement/HarmonyWorkspace.swift
    var url = URL(fileURLWithPath: sourceFile)
    for _ in 0..<4 { url.deleteLastPathComponent() }
    return HarmonyWorkspace(root: url)
  }

  /// The server package.
  public var server: URL { root.appending(path: "Server", directoryHint: .isDirectory) }
  /// The app package.
  public var app: URL { root.appending(path: "App", directoryHint: .isDirectory) }
  /// The tunnel package: the agent and its `harmony-tunnel` executable.
  public var tunnel: URL { root.appending(path: "Tunnel", directoryHint: .isDirectory) }
  /// The server's executable built in `configuration`.
  public func serverExecutable(_ configuration: BuildConfiguration) -> URL {
    server.appending(path: ".build/\(configuration.rawValue)/harmonyd", directoryHint: .notDirectory)
  }

  /// The server executable built last, debug or release; the release path
  /// when neither exists yet, so the error names it.
  ///
  /// - Throws: The error of reading the modification date of an executable that exists.
  public var latestServerExecutable: URL {
    get throws {
      let built = try BuildConfiguration.allCases.map(serverExecutable).compactMap { url -> (URL, Date)? in
        guard FileManager.default.fileExists(atPath: url.path),
          let date = try url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        else { return nil }
        return (url, date)
      }
      return built.max { $0.1 < $1.1 }?.0 ?? serverExecutable(.release)
    }
  }
  /// The app package manifest, absent until the app is a SwiftPM package.
  public var appManifest: URL { app.appending(path: "Package.swift", directoryHint: .notDirectory) }
  /// xtool's manifest for the app.
  public var xtoolManifest: URL { app.appending(path: "xtool.yml", directoryHint: .notDirectory) }
  /// The version keys written before each iOS build; `xtool.yml` names it as `infoPath`.
  public var versionInfoPlist: URL { app.appending(path: ".build/Version-Info.plist", directoryHint: .notDirectory) }
}

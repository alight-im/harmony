// Host only: no Wasm module has a home folder to look in, and finding one
// (`NSHomeDirectory`) is full Foundation's.
#if !os(WASI)
import Foundation

/// Where Harmony and the sign-ins beside it keep files in a person's home,
/// named once: for the programs that write there and for the guard that
/// keeps scripts out (``HSRPrivateFolders``).
public enum HarmonyLocations {
  /// The person's home folder. On Linux `HOME` says it, as for every other
  /// program there: Foundation reads the password file instead.
  public static var home: URL {
    #if os(Linux)
      if let home = value("HOME") { return URL(filePath: home, directoryHint: .isDirectory) }
    #endif
    return accountHome
  }

  /// The home the system lists for the account, which Alight Account uses.
  public static var accountHome: URL { URL(filePath: NSHomeDirectory(), directoryHint: .isDirectory) }

  private static func value(
    _ name: String, in environment: [String: String] = ProcessInfo.processInfo.environment
  ) -> String? {
    environment[name].flatMap { $0.isEmpty ? nil : $0 }
  }

  private static func folder(
    _ name: String, in environment: [String: String] = ProcessInfo.processInfo.environment
  ) -> URL? {
    value(name, in: environment).map { URL(filePath: $0, directoryHint: .isDirectory) }
  }

  /// `~/Library/Application Support` on Darwin, `%LOCALAPPDATA%` on
  /// Windows, `$XDG_DATA_HOME` or `~/.local/share` elsewhere.
  public static var dataDirectory: URL {
    #if canImport(Darwin)
      return URL.applicationSupportDirectory
    #elseif os(Windows)
      return folder("LOCALAPPDATA")
        ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? home
    #else
      return folder("XDG_DATA_HOME") ?? home.appending(path: ".local/share", directoryHint: .isDirectory)
    #endif
  }

  /// The folder of Harmony's own in a data or cache folder: the tunnel's
  /// settings, device key and replicas, and HSR's cache.
  public static let name = "Harmony"
  /// Harmony's folder in the home itself: Apps' modules, mounts, the Bot's
  /// folder and a developer server's state.
  public static let stateName = ".harmony"
  /// The Bot's folder and the mounts, inside ``stateName``.
  public static let botName = "bot"
  public static let mountsName = "mounts"
  /// Where the `harmony` command is installed, in a data folder.
  public static let commandName = "harmony-cli"
  /// The configuration folder's name under `.config`.
  public static let configName = "harmony"

  public static var data: URL { dataDirectory.appending(path: name, directoryHint: .isDirectory) }

  public static func state(in home: URL) -> URL { home.appending(path: stateName, directoryHint: .isDirectory) }

  /// Every private folder as it may be for a person whose home is `home`.
  public static func privateFolders(
    home: URL, environment: [String: String] = ProcessInfo.processInfo.environment
  ) -> [URL] {
    func under(_ base: URL, _ path: String) -> URL { base.appending(path: path, directoryHint: .isDirectory) }
    var folders = [
      // Alight Account's sign-ins and Cairn's.
      under(home, ".alight"), under(home, ".cairn"),
      under(home, ".config/" + configName), state(in: home),
      under(home, ".local/share/" + commandName),
    ]
    if let config = folder("XDG_CONFIG_HOME", in: environment) { folders.append(under(config, configName)) }
    // The sign-in's files alone: `CAIRN_HOME` may be as broad as the home.
    if let cairn = folder("CAIRN_HOME", in: environment) {
      folders += [cairn.appending(path: "config.json"), cairn.appending(path: "daemon.json")]
    }
    #if os(macOS)
      folders += [
        under(home, "Library/Application Support/" + name), under(home, "Library/Caches/" + name),
        under(home, "Library/Group Containers/F3U5976KWH.com.sundaycloud.cairn"),
      ]
    #elseif os(Windows)
      if let data = folder("APPDATA", in: environment) { folders.append(under(data, name)) }
    #else
      folders += [under(home, ".local/share/" + name), under(home, ".cache/" + name)]
      if let data = folder("XDG_DATA_HOME", in: environment) { folders += [under(data, name), under(data, commandName)] }
      if let cache = folder("XDG_CACHE_HOME", in: environment) { folders.append(under(cache, name)) }
    #endif
    return folders
  }
}
#endif

// Host only: no Wasm module has a home folder to look in, and finding one
// (`NSHomeDirectory`) is full Foundation's.
#if !os(WASI)
import Foundation
import HarmonyLocations

/// Harmony's own private folders on this computer, and the sign-ins beside
/// them: credentials, the daemon's secret, the tunnel's device key and
/// replicas, installed Apps (docs/CLI.md, Why this is the only door).
///
/// A script sees its whole Work folder through WASI, not only through
/// `HSR.files`, so no check on paths inside the script can keep these out.
/// Instead a Work folder may never be one of them, hold one or lie inside
/// one: the host refuses to run a script in such a folder.
public enum HSRPrivateFolders {
  /// The folders, as they are on this computer.
  public static var all: [URL] { folders(of: homes) }

  // Both homes, where `HOME` and the password file disagree: what Harmony
  // and Alight Account keep may be under either.
  private static var homes: [URL] {
    let homes = [HarmonyLocations.home, HarmonyLocations.accountHome]
    return homes[0].path == homes[1].path ? [homes[0]] : homes
  }

  private static func folders(of homes: [URL], environment: [String: String] = ProcessInfo.processInfo.environment)
    -> [URL]
  {
    homes.flatMap { HarmonyLocations.privateFolders(home: $0, environment: environment) }
  }

  /// The private folder `workFolder` is, holds or lies inside; nil when it
  /// does none of these. A mount and the Bot's folder, which live inside
  /// Harmony's state folder to be worked in, are none.
  public static func contained(in workFolder: URL) -> URL? {
    contained(in: workFolder, homes: homes)
  }

  /// Both are compared as named and as their links resolve: a private folder
  /// may be a link, and so may the way to it.
  static func contained(
    in workFolder: URL, homes: [URL], environment: [String: String] = ProcessInfo.processInfo.environment
  ) -> URL? {
    let states = homes.map { HarmonyLocations.state(in: $0) }.flatMap(paths)
    let works = paths(of: workFolder).filter { work in !states.contains { isWorkable(work, in: $0) } }
    return folders(of: homes, environment: environment).first { folder in
      paths(of: folder).contains { privatePath in
        works.contains { work in privatePath == work || holds(work, privatePath) || holds(privatePath, work) }
      }
    }
  }
  /// Whether `work` is the Bot's folder or a mount in `state`, or inside one.
  private static func isWorkable(_ work: String, in state: String) -> Bool {
    guard holds(state, work) else { return false }
    let parts = work.dropFirst(state.count + 1).split(separator: "/")
    if parts.first.map(String.init) == HarmonyLocations.botName { return true }
    // A dot name in `mounts` is Harmony's notes on them.
    return parts.count > 1 && parts[0] == HarmonyLocations.mountsName[...] && !parts[1].hasPrefix(".")
  }

  private static func holds(_ folder: String, _ other: String) -> Bool {
    other.hasPrefix(folder == "/" ? "/" : folder + "/")
  }

  private static func paths(of url: URL) -> [String] {
    let named = url.standardizedFileURL
    return [named, named.resolvingSymlinksInPath()].map { url in
      let path = url.path(percentEncoded: false)
      let trimmed = path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
      // These file systems take a name in any case.
      #if os(macOS) || os(Windows)
        return trimmed.lowercased()
      #else
        return trimmed
      #endif
    }
  }
}
#endif

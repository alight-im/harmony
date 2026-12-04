#if os(macOS) || os(Linux)
import Foundation
import HarmonyLocations
import HSRAppPackage

/// The executables installed Apps declare in `HostTools`, and whether this
/// computer has them (PLUGIN_ARCHITECTURE.md, Required host tools). A tool
/// counts as present exactly when a host-process call would find it: an
/// executable the host process router would use, including Harmony and
/// Cairn's configured and installed locations.
public enum HSRHostTools {
  /// The executable the host process router would use, or nil when absent.
  public static func locate(_ name: String) -> URL? {
    locate(name, in: HSRLoginEnvironment.path, environment: ProcessInfo.processInfo.environment, home: HarmonyLocations.home)
  }

  static func locate(_ name: String, in folders: [String], environment: [String: String], home: URL) -> URL? {
    guard HSRAppPackage.isValidHostTool(name) else { return nil }
    func executable(_ candidate: URL) -> Bool {
      let path = candidate.path(percentEncoded: false)
      var isDirectory: ObjCBool = false
      return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && !isDirectory.boolValue
        && FileManager.default.isExecutableFile(atPath: path)
    }
    let special: (variable: String, installed: String)?
    switch name {
    case "harmony": special = ("HARMONY_CLI_EXECUTABLE", ".local/share/\(HarmonyLocations.commandName)/harmony")
    case "cairn": special = ("HARMONY_CAIRN_EXECUTABLE", "Applications/Cairn.app/Contents/Helpers/cairn")
    default: special = nil
    }
    if let special, let path = environment[special.variable] {
      let configured = URL(filePath: path)
      if executable(configured) { return configured }
    }
    for folder in folders {
      let candidate = URL(filePath: folder).appending(path: name)
      if executable(candidate) { return candidate }
    }
    if let special {
      let installed = home.appending(path: special.installed)
      if executable(installed) { return installed }
    }
    return nil
  }

  /// Every declared tool of `installed` (of `app` alone when given), with
  /// where it was found, ordered by App and then as declared.
  public static func statuses(of installed: [HSRInstalledApps.Interface], app: String? = nil) -> [HSRHostTool] {
    installed.filter { app == nil || $0.app == app }.flatMap { interface in
      interface.hostTools.map { tool in
        HSRHostTool(
          app: interface.app, appName: interface.name, tool: tool,
          path: locate(tool)?.path(percentEncoded: false))
      }
    }
  }

  /// What a computer reports with its heartbeat: the declared tools it has
  /// and the ones it lacks, each once, sorted.
  public static func report(of installed: [HSRInstalledApps.Interface]) -> (found: [String], missing: [String]) {
    let statuses = statuses(of: installed)
    let found = Set(statuses.filter(\.isAvailable).map(\.tool))
    let missing = Set(statuses.map(\.tool)).subtracting(found)
    return (found.sorted(), missing.sorted())
  }
}
#endif

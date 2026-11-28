/// The version control systems an account can review: its enabled Apps
/// whose current version declares an adapter (docs/REVIEW.md, Adapters).
public enum VersionControlRegistry {
  /// `owner`'s systems, by name. When two Apps declare one system the
  /// built-in App wins, then the one whose current version was uploaded
  /// first.
  public static func systems(owner: String, rows: HarmonyRows) async throws -> [VersionControlSystem] {
    let apps = try await rows.all(AppRecord.self, where: [.equals("owner", owner)]).filter(\.enabled)
    let versions = try await rows.all(AppVersionRecord.self, where: [.equals("owner", owner)])
    var candidates: [(system: VersionControlSystem, builtIn: Bool, uploaded: Int64)] = []
    for app in apps {
      guard let current = versions.first(where: { $0.app == app.app && $0.version == app.current }),
        let declaration = current.details.versionControl
      else { continue }
      candidates.append((
        VersionControlSystem(system: declaration.system, name: declaration.name, app: app.app, appName: app.name),
        app.builtIn, current.uploaded))
    }
    let ordered = candidates.sorted { left, right in
      if left.builtIn != right.builtIn { return left.builtIn }
      return (left.uploaded, left.system.app) < (right.uploaded, right.system.app)
    }
    var chosen: [String: VersionControlSystem] = [:]
    for candidate in ordered where chosen[candidate.system.system] == nil {
      chosen[candidate.system.system] = candidate.system
    }
    return chosen.values.sorted { ($0.name.lowercased(), $0.system) < ($1.name.lowercased(), $1.system) }
  }

  /// The App that adapts `system` for `owner`, or nil when none does.
  public static func system(_ system: String, owner: String, rows: HarmonyRows) async throws -> VersionControlSystem? {
    try await systems(owner: owner, rows: rows).first { $0.system == system }
  }
}

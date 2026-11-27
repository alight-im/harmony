#if os(macOS) || os(Linux)
import Foundation

/// The App plugin and Helper modules this process has parsed, shared by all
/// script runs (PLUGIN_ARCHITECTURE.md, Loading modules).
///
/// Parsing a full Swift App module takes about a second; every operation
/// still runs in a fresh instance, so keeping the parsed module shares no
/// state between operations. A run starts from ``modules()`` and hands back
/// what it parsed with ``remember(_:)``. An entry is used only while its
/// `.hsr` file keeps the size and modification time it was parsed from.
public actor HSRPluginModuleCache {
  /// The one cache of this process.
  public static let shared = HSRPluginModuleCache()

  /// The most modules kept; the least recently stored go first. Each holds
  /// its binary and parsed form, tens of megabytes for a Swift module.
  public static let maximumModules = 8

  private var entries: [HSRPluginModuleKey: HSRPluginModuleEntry] = [:]
  /// Keys from the least to the most recently stored.
  private var order: [HSRPluginModuleKey] = []

  public init() {}

  /// Every module kept, for a run to start from.
  public func modules() -> [HSRPluginModuleKey: HSRPluginModuleEntry] { entries }

  /// Keeps the modules a run parsed, replacing older versions of the same
  /// files, and drops the least recently stored beyond ``maximumModules``.
  public func remember(_ loaded: [HSRPluginModuleKey: HSRPluginModuleEntry]) {
    for (key, entry) in loaded {
      entries[key] = entry
      order.removeAll { $0 == key }
      order.append(key)
    }
    while order.count > Self.maximumModules {
      entries.removeValue(forKey: order.removeFirst())
    }
  }
}
#endif

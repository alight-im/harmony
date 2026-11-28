#if os(macOS) || os(Linux)
import Foundation

/// The App modules one script run has parsed: the run's App plugin and
/// Helper calls answer from here while the `.hsr` file is unchanged, so a
/// script that calls an App in a loop parses its module once, not per call
/// (PLUGIN_ARCHITECTURE.md, Loading modules).
///
/// A session belongs to one run and is used only on the thread that runs it:
/// the WebAssembly host calls `hsr.call` synchronously, inside the run, and
/// App calls nest the same way. It is deliberately not `Sendable`; what it
/// loaded goes to the process-wide ``HSRPluginModuleCache`` through
/// ``loaded`` once the run ends.
public final class HSRPluginModuleSession {
  /// Modules parsed before the run, from the process-wide cache.
  private var known: [HSRPluginModuleKey: HSRPluginModuleEntry]
  /// The modules this run parsed itself.
  public private(set) var loaded: [HSRPluginModuleKey: HSRPluginModuleEntry] = [:]

  /// A session that starts with the modules `known` already parsed.
  public init(known: [HSRPluginModuleKey: HSRPluginModuleEntry]) {
    self.known = known
  }

  /// The parsed module for `key`, when it was parsed from the file's current
  /// version `identity`.
  func module(for key: HSRPluginModuleKey, identity: HSRPluginFileIdentity) -> HSRWasmModule? {
    guard let entry = loaded[key] ?? known[key], entry.identity == identity else { return nil }
    // Cranelift's build replaces WasmKit's once it is on disk, for this run
    // and, through ``loaded``, for the process.
    if let optimized = entry.module.optimized() {
      remember(optimized, for: key, identity: identity)
      return optimized
    }
    return entry.module
  }

  /// Keeps `module`, parsed from version `identity` of `key`'s file, for the
  /// rest of the run and for the process-wide cache.
  func remember(_ module: HSRWasmModule, for key: HSRPluginModuleKey, identity: HSRPluginFileIdentity) {
    let entry = HSRPluginModuleEntry(identity: identity, module: module)
    known[key] = entry
    loaded[key] = entry
  }
}
#endif

#if os(macOS) || os(Linux)
import Foundation

/// One parsed App module and the version of the `.hsr` file it came from.
public struct HSRPluginModuleEntry: Sendable {
  /// The file's version the module was parsed from.
  public let identity: HSRPluginFileIdentity
  /// The parsed module, instantiated afresh for every operation.
  public let module: HSRWasmModule

  public init(identity: HSRPluginFileIdentity, module: HSRWasmModule) {
    self.identity = identity
    self.module = module
  }
}
#endif

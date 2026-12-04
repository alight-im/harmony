#if os(macOS) || os(Linux)
import Foundation
import HSRAppPackage
import Kten

/// Loads Apps' prebuilt modules from the `.hsr` files in one plugins folder
/// (PLUGIN_ARCHITECTURE.md, The `.hsr` file). Loading never compiles.
public actor HSRPluginRegistry {
  public let directory: URL
  private var loaded: [String: HSRWasmModule] = [:]

  public init(directory: URL) {
    self.directory = directory.standardizedFileURL.resolvingSymlinksInPath()
  }

  public var loadedPluginIDs: Set<String> { Set(loaded.keys) }

  /// Runs one export of an App's plugin and releases its module once the
  /// operation finishes.
  public func invoke(_ appID: String, export: String, arguments: [UInt32] = []) throws -> UInt32 {
    let module = try load(appID)
    defer { loaded.removeValue(forKey: appID) }
    return try module.invoke(export, arguments: arguments)
  }

  /// Loads one App's plugin module into the on-demand cache.
  public func load(_ appID: String) throws -> HSRWasmModule {
    if let module = loaded[appID] { return module }
    let module = try Self.loadModule(appID, component: .plugin, directory: directory)
    loaded[appID] = module
    return module
  }

  /// Invokes one App's plugin or Helper for one operation, in a fresh
  /// instance that is released when the operation finishes.
  ///
  /// The parsed module comes from `modules` while the App's `.hsr` file is
  /// unchanged; otherwise the file is read, its module parsed and kept in
  /// `modules` for the run's later calls (PLUGIN_ARCHITECTURE.md, Loading
  /// modules). `hostCall` answers the module's own requests, on this thread.
  public nonisolated static func call(
    appID: String, component: HSRPluginComponent, operation: String, payload: Data,
    directory: URL, modules: HSRPluginModuleSession,
    hostCall: @escaping (Data) -> Data,
    cancellation: HSRCancellationToken = HSRCancellationToken()
  ) throws -> Data {
    let file = try packageFile(appID, in: directory)
    let identity = try HSRPluginFileIdentity(file)
    let key = HSRPluginModuleKey(file: file, component: component)
    let module: HSRWasmModule
    if let known = modules.module(for: key, identity: identity) {
      module = known
    } else {
      module = try loadModule(appID, component: component, file: file)
      modules.remember(module, for: key, identity: identity)
    }
    let answer = try module.invokeHSRPlugin(
      appID: appID, operation: operation, payload: payload,
      hostCall: hostCall, cancellation: cancellation)
    guard HSRWire.isDocument(answer) else { throw HSRPluginRegistryError.builtForAnotherHarmony(appID) }
    return answer
  }

  public func unload(_ appID: String) { loaded.removeValue(forKey: appID) }

  /// The App with id `appID` among the `.hsr` files in `directory`.
  ///
  /// - Throws: ``HSRAppPackageError/notInstalled`` when no file there has
  ///   that id; the decoding or validation error of a file that does.
  public nonisolated static func package(_ appID: String, in directory: URL) throws -> HSRAppPackage {
    try package(appID, file: packageFile(appID, in: directory))
  }

  /// The `.hsr` file of the App with id `appID` in `directory`.
  ///
  /// - Throws: ``HSRAppPackageError/invalidID(_:)`` for an id that is not
  ///   one; ``HSRAppPackageError/notInstalled(_:)`` when no such file exists.
  nonisolated static func packageFile(_ appID: String, in directory: URL) throws -> URL {
    guard HSRAppPackage.isValidID(appID) else { throw HSRAppPackageError.invalidID(appID) }
    let base = directory.standardizedFileURL.resolvingSymlinksInPath()
    guard FileManager.default.fileExists(atPath: base.path(percentEncoded: false)) else {
      throw HSRAppPackageError.notInstalled(appID)
    }
    // A device keeps each App as `<id>.hsr` (PLUGIN_ARCHITECTURE.md, Every
    // device has every App): only that file is read, never the others, which
    // are hundreds of megabytes together.
    let file = base.appending(path: "\(appID).\(HSRAppPackage.fileExtension)", directoryHint: .notDirectory)
    guard FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) else {
      throw HSRAppPackageError.notInstalled(appID)
    }
    return file
  }

  /// Reads the App `appID` from its `.hsr` file.
  private static func package(_ appID: String, file: URL) throws -> HSRAppPackage {
    let package = try read(file)
    guard package.id == appID else { throw HSRAppPackageError.notInstalled(appID) }
    return package
  }

  /// Reads and checks one `.hsr` file.
  public nonisolated static func read(_ file: URL) throws -> HSRAppPackage {
    let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
    let limit = 2 * HSRWasmModule.maximumModuleBytes + 2 * HSRAppPackage.maximumUIModuleBytes + 64 * 1024
    guard size <= limit else { throw HSRAppPackageError.moduleTooLarge(file.lastPathComponent, size) }
    let package = try KtenDecoder().decode(HSRAppPackage.self, from: Data(contentsOf: file))
    try package.validate()
    return package
  }

  private static func loadModule(
    _ appID: String, component: HSRPluginComponent, directory: URL
  ) throws -> HSRWasmModule {
    try loadModule(appID, component: component, file: packageFile(appID, in: directory))
  }

  /// Reads one App's `.hsr` file and parses the module of `component`.
  private static func loadModule(
    _ appID: String, component: HSRPluginComponent, file: URL
  ) throws -> HSRWasmModule {
    let package = try package(appID, file: file)
    let bytes: Data?
    switch component {
    case .plugin: bytes = package.plugin
    case .helper: bytes = package.helper
    }
    guard let bytes else { throw HSRAppPackageError.componentMissing(appID, component.rawValue) }
    return try HSRWasmModule(bytes: bytes)
  }
}

/// An installed App whose plugin ran but cannot be used.
public enum HSRPluginRegistryError: Error, Equatable, Sendable, LocalizedError {
  /// The plugin of the App with this id answered in another encoding than
  /// HSR's (``HSRWire``): it was built for another version of Harmony.
  case builtForAnotherHarmony(String)

  public var errorDescription: String? {
    switch self {
    case .builtForAnotherHarmony(let app):
      "The installed App \(app) was built for another version of Harmony, so its answers cannot be read. "
        + "Install its current version; if this is the current one, its maker has to build and publish it again."
    }
  }
}
#endif

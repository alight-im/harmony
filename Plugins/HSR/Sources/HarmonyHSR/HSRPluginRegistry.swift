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

  /// Loads, invokes and releases one App's plugin or Helper for one
  /// operation.
  public nonisolated static func call(
    appID: String, component: HSRPluginComponent, operation: String, payload: Data,
    directory: URL, hostCall: @escaping @Sendable (Data) -> Data,
    cancellation: HSRCancellationToken = HSRCancellationToken()
  ) throws -> Data {
    let module = try loadModule(appID, component: component, directory: directory)
    return try module.invokeHSRPlugin(
      appID: appID, operation: operation, payload: payload,
      hostCall: hostCall, cancellation: cancellation)
  }

  public func unload(_ appID: String) { loaded.removeValue(forKey: appID) }

  /// The App with id `appID` among the `.hsr` files in `directory`.
  ///
  /// - Throws: ``HSRAppPackageError/notInstalled`` when no file there has
  ///   that id; the decoding or validation error of a file that does.
  public nonisolated static func package(_ appID: String, in directory: URL) throws -> HSRAppPackage {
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
    let package = try package(appID, in: directory)
    let bytes: Data?
    switch component {
    case .plugin: bytes = package.plugin
    case .helper: bytes = package.helper
    }
    guard let bytes else { throw HSRAppPackageError.componentMissing(appID, component.rawValue) }
    return try HSRWasmModule(bytes: bytes)
  }
}
#endif

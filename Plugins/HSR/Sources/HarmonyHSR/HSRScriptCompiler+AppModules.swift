#if os(macOS) || os(Linux)
import Foundation
import HSRAppPackage

/// Modules a script links beyond the prebuilt HSR ones: their folders (for
/// `-I`) and object files.
struct HSRScriptExtraModules: Sendable {
  var includes: [URL] = []
  var objects: [URL] = []

  mutating func add(_ module: (folder: URL, object: URL)) {
    includes.append(module.folder)
    objects.append(module.object)
  }
}

/// The script modules of installed Apps (PLUGIN_ARCHITECTURE.md, Script
/// interfaces): each App's module and each of its groups' is written from
/// the App's interface and compiled the first time a script imports it,
/// then kept for this program's build and that exact source, so enabling,
/// disabling or updating one App rebuilds only that App's modules. A
/// group's module holds only the functions the script uses and the types
/// they need, so each set a script uses is its own small build.
extension HSRScriptCompiler {
  /// The modules `source` imports: `import HSRSwift`, `@_exported import
  /// HSRSwift`, `import HSRSwift.Foo`, `import struct HSRSwift.Foo` all
  /// import `HSRSwift`.
  static func importedModules(_ source: String) -> Set<String> {
    let kinds: Set<Substring> = ["class", "struct", "enum", "protocol", "typealias", "func", "var", "let"]
    var modules: Set<String> = []
    // A semicolon ends a statement too: `import HSRSwift; Show(1)`.
    for line in source.split(whereSeparator: { $0.isNewline || $0 == ";" }) {
      let words = line.trimmingCharacters(in: .whitespaces).split(separator: " ")
      guard let index = words.firstIndex(of: "import"),
        let module = words.dropFirst(index + 1).first(where: { !kinds.contains($0) })
      else { continue }
      modules.insert(String(module.split(separator: ".").first ?? module))
    }
    return modules
  }

  /// The installed Apps' modules `source` imports, each after the modules
  /// it builds on (a group's after its App's).
  ///
  /// - Throws: When the installed Apps' folder cannot be listed.
  func appModules(importedBy source: String) throws -> [HSRScriptModuleSource] {
    let imported = Self.importedModules(source)
    guard !imported.isEmpty else { return [] }
    // A group's module holds only what the script uses (HSRScriptModuleSource.uses).
    let uses = HSRScriptModuleSource.identifiers(in: source)
    var available: [String: HSRScriptModuleSource] = [:]
    for installed in try installedApps().interfaces {
      for module in installed.interface.modules {
        available[module.name] = HSRScriptModuleSource(interface: installed.interface, group: module.group, uses: uses)
      }
    }
    var ordered: [HSRScriptModuleSource] = []
    func add(_ name: String) {
      guard let module = available[name], !ordered.contains(where: { $0.moduleName == name }) else { return }
      for dependency in module.dependencies { add(dependency) }
      ordered.append(module)
    }
    for name in imported.sorted() { add(name) }
    return ordered
  }

  /// The installed Apps, each `.hsr` read again only when its size or
  /// modification time changed: an App's file is tens of megabytes.
  public func installedApps() throws -> HSRInstalledApps.Reading {
    var reading = HSRInstalledApps.Reading()
    var seen: Set<String> = []
    for file in try HSRInstalledApps.files(in: pluginDirectories) {
      let values = try file.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
      let stamp = "\(values.fileSize ?? 0) \(values.contentModificationDate?.timeIntervalSince1970 ?? 0)"
      let path = file.path(percentEncoded: false)
      seen.insert(path)
      if let cached = interfaceCache[path], cached.stamp == stamp {
        reading.add(cached.interface)
      } else {
        let interface = HSRInstalledApps.interface(of: file)
        interfaceCache[path] = (stamp, interface)
        reading.add(interface)
      }
    }
    for path in interfaceCache.keys where !seen.contains(path) { interfaceCache.removeValue(forKey: path) }
    return reading
  }

  /// `output` of a failed script build, with the Apps that could not be read
  /// when a module is missing: theirs may be the one the script imports.
  func explained(_ output: String) throws -> String {
    guard output.contains("no such module") else { return output }
    let unreadable = try installedApps().unreadable.compactMap(\.errorDescription)
    return unreadable.isEmpty ? output : output + "\n" + unreadable.joined(separator: "\n")
  }

  /// The module `module`'s folder and object file, written from its
  /// interface and compiled for WebAssembly against the prebuilt modules
  /// (and `dependencies`' folders), unless this program's build already
  /// compiled exactly this source.
  func appModule(
    _ module: HSRScriptModuleSource, dependencies: [URL], timeoutSeconds: Int64
  ) async throws -> (folder: URL, object: URL) {
    let root = buildDirectory.appending(path: "app-modules", directoryHint: .isDirectory)
    let stamp = Self.hashStamp()
    let source = module.source
    let name = module.moduleName
    let folderName = "\(name)-\(Self.hashText(source))"
    let modules = root.appending(path: stamp, directoryHint: .isDirectory)
    // Other program builds' modules, and this module's older sources, go.
    if FileManager.default.fileExists(atPath: root.path(percentEncoded: false)) {
      for entry in try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
      where entry.lastPathComponent != stamp {
        try FileManager.default.removeItem(at: entry)
      }
    }
    let folder = modules.appending(path: folderName, directoryHint: .isDirectory)
    let object = folder.appending(path: "\(name).o")
    let ready = folder.appending(path: "ready")
    if FileManager.default.fileExists(atPath: ready.path(percentEncoded: false)) {
      // Marks it used now, so the oldest of this module's builds go first.
      try FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: ready.path(percentEncoded: false))
      return (folder, object)
    }
    try removeOldBuilds(of: name, in: modules)

    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let file = folder.appending(path: "\(name).swift")
    try source.write(to: file, atomically: true, encoding: .utf8)
    guard let compile = try moduleBuild(name: name, folder: folder, object: object, dependencies: dependencies) else {
      throw HSRScriptCompilerError.appModulesNeedSDK
    }
    try await run(
      compile.executable, compile.arguments + [file.path(percentEncoded: false)], timeoutSeconds: timeoutSeconds,
      log: folder.appending(path: "compiler.log"))
    try Data(name.utf8).write(to: ready)
    return (folder, object)
  }

  /// The most builds of one module kept: a group's module differs with the
  /// functions each script uses, and scripts of one task use a few sets.
  static let maximumModuleBuilds = 8

  /// Removes `name`'s least recently used builds in `modules` beyond
  /// ``maximumModuleBuilds`` less one, making room for a new one.
  private func removeOldBuilds(of name: String, in modules: URL) throws {
    guard FileManager.default.fileExists(atPath: modules.path(percentEncoded: false)) else { return }
    var builds: [(folder: URL, used: Date)] = []
    for entry in try FileManager.default.contentsOfDirectory(at: modules, includingPropertiesForKeys: nil)
    where entry.lastPathComponent.hasPrefix("\(name)-") {
      let ready = entry.appending(path: "ready")
      // A build that never finished is removed first.
      let used = FileManager.default.fileExists(atPath: ready.path(percentEncoded: false))
        ? try ready.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate ?? .distantPast
        : .distantPast
      builds.append((entry, used))
    }
    for build in builds.sorted(by: { $0.used < $1.used }).dropLast(Self.maximumModuleBuilds - 1) {
      try FileManager.default.removeItem(at: build.folder)
    }
  }
}
#endif

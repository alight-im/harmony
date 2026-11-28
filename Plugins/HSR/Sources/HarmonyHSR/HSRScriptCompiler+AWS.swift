#if os(macOS) || os(Linux)
import Foundation
import HSRAWSCodegen
import HSRToolList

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

/// AWS service modules (PLUGIN_ARCHITECTURE.md, Harmony's Apps, AWS): there
/// are hundreds, far too many to prebuild, so each is generated from the
/// pinned models (AWSModels/) and compiled the first time a script imports
/// it, then kept for this program's build like the prebuilt modules.
extension HSRScriptCompiler {
  /// Module name (`HSRAWSEC2`) → the model it comes from (`ec2`), from the tool list.
  static let awsModuleModels: [String: String] = Dictionary(
    HSRToolList.awsTools.map { ($0.module, $0.modelName) }, uniquingKeysWith: { first, _ in first })

  /// The modules `source` imports: `import HSRSwift`, `@_exported import
  /// HSRSwift`, `import HSRSwift.Foo`, `import struct HSRSwift.Foo` all
  /// import `HSRSwift`.
  static func importedModules(_ source: String) -> Set<String> {
    let kinds: Set<Substring> = ["class", "struct", "enum", "protocol", "typealias", "func", "var", "let"]
    var modules: Set<String> = []
    for line in source.split(whereSeparator: \.isNewline) {
      let words = line.trimmingCharacters(in: .whitespaces).split(separator: " ")
      guard let index = words.firstIndex(of: "import"),
        let module = words.dropFirst(index + 1).first(where: { !kinds.contains($0) })
      else { continue }
      modules.insert(String(module.split(separator: ".").first ?? module))
    }
    return modules
  }

  /// The AWS service modules `source` imports, with their models.
  static func awsServiceModules(importedBy source: String) -> [(name: String, model: String)] {
    importedModules(source).sorted().compactMap { name in awsModuleModels[name].map { (name, $0) } }
  }

  /// The AWS service module `name`'s folder and object file, generated from
  /// `model` and compiled for WebAssembly against the prebuilt `HSRAWS`
  /// when this program's build has not done it yet.
  func awsServiceModule(_ name: String, model: String, timeoutSeconds: Int64) async throws -> (folder: URL, object: URL) {
    let root = buildDirectory.appending(path: "aws-modules", directoryHint: .isDirectory)
    let stamp = Self.hashStamp()
    if FileManager.default.fileExists(atPath: root.path(percentEncoded: false)) {
      for entry in try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
      where entry.lastPathComponent != stamp {
        try FileManager.default.removeItem(at: entry)
      }
    }
    let folder = root.appending(path: "\(stamp)/\(name)", directoryHint: .isDirectory)
    let object = folder.appending(path: "\(name).o")
    let ready = folder.appending(path: "ready")
    if FileManager.default.fileExists(atPath: ready.path(percentEncoded: false)) { return (folder, object) }

    let store = try AWSModelStore(directory: Self.awsModelsDirectory)
    let module = try AWSCodegen(store: store).module(model)
    let sources = folder.appending(path: "Sources", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: sources, withIntermediateDirectories: true)
    var files: [String] = []
    for file in module.files {
      let url = sources.appending(path: file.name)
      try file.source.write(to: url, atomically: true, encoding: .utf8)
      files.append(url.path(percentEncoded: false))
    }
    guard let compile = try serviceModuleBuild(name: name, folder: folder, object: object) else {
      throw HSRScriptCompilerError.awsModulesNeedSDK
    }
    try await run(compile.executable, compile.arguments + files, timeoutSeconds: timeoutSeconds, log: folder.appending(path: "compiler.log"))
    try Data(name.utf8).write(to: ready)
    return (folder, object)
  }

  /// The pinned AWS models, beside the package's sources.
  static var awsModelsDirectory: URL {
    URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
      .appending(path: "AWSModels", directoryHint: .isDirectory)
  }
}
#endif

#if os(macOS) || os(Linux)
import Foundation
import HSRAppPackage
import HSRScriptInterfaceExtraction

/// The typed tools defined by one Work folder. They run as the calling
/// script, without the installed plugin's host capabilities.
struct HSRProjectExtensions: Sendable {
  private var declarations: [ProjectScriptExtension] = []

  init() {}

  init(workFolder: URL, installed: HSRInstalledApps.Reading) throws {
    let files = try HSRProjectSources.read(in: workFolder)
    guard !files.isEmpty else { return }
    let interfaces = Dictionary(grouping: installed.interfaces, by: \.interface.module)
    var reserved = [String: Set<String>]()
    for (file, source) in files {
      for function in try ProjectScriptExtension.parse(source, file: file) {
        let module = function.module
        guard let candidates = interfaces[module] else { continue }
        guard candidates.count == 1, let base = candidates.first?.interface else {
          throw ProjectExtensionError(file: file, reason: "Enable just one App providing \(module).")
        }
        if reserved[module] == nil {
          var names = Set(base.functions(in: nil).map(\.name))
          names.formUnion(base.groups.map(\.name))
          names.formUnion(base.types.map { String($0.name.split(separator: ".").last ?? "") })
          reserved[module] = Set(names.map { $0.replacingOccurrences(of: "`", with: "") })
        }
        guard reserved[module, default: []].insert(function.name).inserted else {
          throw ProjectExtensionError(file: file, reason: "\(module).\(function.name) already exists. Use a distinct function name.")
        }
        guard declarations.count < 128 else {
          throw ProjectExtensionError(file: file, reason: "Keep at most 128 project functions.")
        }
        declarations.append(function)
      }
    }
  }

  /// Headers and doc comments only. No project implementation is forwarded
  /// to a tool consumer or added to the installed App's script interface.
  var tools: [HSRToolInfo] {
    declarations.map {
      var tool = HSRToolInfo(name: "\($0.module).\($0.name)", plugin: $0.module,
                             header: $0.header, description: "Project extension. " + $0.documentation)
      tool.projectExtension = true
      return tool
    }
  }

  /// Include only tools from explicitly imported modules. Follow local
  /// calls so a typed wrapper may use another wrapper in the same project.
  func applying(to source: String, imports: Set<String>) -> String {
    let candidates = declarations.filter { imports.contains($0.module) }
    guard !candidates.isEmpty else { return source }
    let byName = Dictionary(grouping: candidates, by: \.name)
    var pending = Array(HSRScriptModuleSource.identifiers(in: source).intersection(byName.keys))
    var used = Set<String>()
    while let name = pending.popLast() {
      guard used.insert(name).inserted else { continue }
      for function in byName[name] ?? [] {
        let identifiers = HSRScriptModuleSource.identifiers(in: function.declaration)
        pending.append(contentsOf: identifiers.intersection(byName.keys).subtracting(used))
      }
    }
    guard !used.isEmpty else { return source }
    let additions = candidates.filter { used.contains($0.name) }.map(\.declaration)
    return source + "\n\nimport HarmonyHSR\n" + additions.joined(separator: "\n")
  }
}
#endif

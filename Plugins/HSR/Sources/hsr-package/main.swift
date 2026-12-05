import Foundation
import HSRAppManifest
import HSRAppPackage
import HSRScriptInterfaceExtraction
import Kten
import KwiftLog

/// `hsr-package`: writes an App's `.hsr` file from its App folder
/// (PLUGIN_ARCHITECTURE.md, The `.hsr` file, Writing App.klist).
///
///     hsr-package <App folder> [--output <file.hsr>] [--built <folder>] [--from <old.hsr>]
///                 [--patch <number>]
///     hsr-package <App folder> --plan
///     hsr-package build-apps <Kit folder> [--jobs N] [App folder names ...]
///     hsr-package render-icons <Kit folder> [App ids ...]
///
/// The folder's `App.klist` says everything about the App. Its script
/// interface is extracted from the folder named after its `Module` (in the
/// App folder, and in `--built`), plus any part the build generated as data,
/// `<built>/<Module>.interface` (AWS's services), taken as is. Its modules' files are looked for in the App folder, then in
/// `--built`; `--from` takes any module still missing from an existing
/// `.hsr`, so an App gains a new interface or version without rebuilding.
/// The version is the klist's, or Harmony's release version for Harmony's
/// own Apps, where `--patch` numbers a later release of the same day; the
/// build number is the time of packaging. `--plan` prints what
/// the App's build needs: `app <id>`, a `build <module file>` line per
/// module, and `internal` for an internal App.
enum PackageCommand {
  static func run(_ arguments: [String], reuse: Set<String> = []) throws {
    guard let path = arguments.first, !path.hasPrefix("--") else { throw PackageCommandError.usage }
    let folder = URL(filePath: path, directoryHint: .isDirectory).standardizedFileURL
    var options: [String: String] = [:]
    var flags: Set<String> = []
    var index = 1
    while index < arguments.count {
      let name = arguments[index]
      guard name.hasPrefix("--") else { throw PackageCommandError.usage }
      if name == "--plan" {
        flags.insert("plan")
        index += 1
        continue
      }
      guard index + 1 < arguments.count else { throw PackageCommandError.usage }
      options[String(name.dropFirst(2))] = arguments[index + 1]
      index += 2
    }
    let manifest = try HSRAppManifest(folder: folder)
    if flags.contains("plan") {
      print("app \(manifest.identifier)")
      for file in manifest.moduleFiles { print("build \(file)") }
      if manifest.internal == true { print("internal") }
      return
    }

    let built = options["built"].map { URL(filePath: $0, directoryHint: .isDirectory) }
    let base = try options["from"].map {
      try KtenDecoder().decode(HSRAppPackage.self, from: try Data(contentsOf: URL(filePath: $0)))
    }
    /// A file the klist names: in the App folder, else in the build's folder.
    func file(_ name: String) -> URL? {
      ([folder] + [built].compactMap { $0 }).map { $0.appending(path: name) }
        .first { FileManager.default.fileExists(atPath: $0.path(percentEncoded: false)) }
    }
    func module(_ name: String?, _ fallback: Data?) throws -> Data? {
      guard let name else { return nil }
      if !reuse.contains(name), let url = file(name) { return try Data(contentsOf: url) }
      guard let fallback else { throw PackageCommandError.missingModule(name) }
      return fallback
    }
    func text(_ name: String?) throws -> String? {
      guard let name else { return nil }
      guard let url = file(name) else { throw PackageCommandError.missingFile(name) }
      return try String(contentsOf: url, encoding: .utf8)
    }

    let patch = try options["patch"].map { text in
      guard let number = Int(text), number > 0 else { throw PackageCommandError.usage }
      return number
    }
    let version = manifest.version ?? (manifest.harmonyRelease == true ? HarmonyRelease.version(patch: patch) : nil)
    guard let version else { throw PackageCommandError.noVersion }
    var interface: HSRScriptInterface?
    if let name = manifest.module {
      let sources = try Self.scriptAPI(module: name, roots: [folder] + [built].compactMap { $0 })
      // A part of the interface the build generated as data (AWS's
      // services): taken as is, never parsed from Swift.
      let generatedFile = built?.appending(path: "\(name).interface")
      let generated = try generatedFile.flatMap { file -> HSRScriptInterface? in
        guard FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) else { return nil }
        return try KtenDecoder().decode(HSRScriptInterface.self, from: Data(contentsOf: file))
      }
      if !sources.isEmpty || generated != nil {
        var extracted = HSRScriptInterface(module: name, functions: [])
        if !sources.isEmpty {
          let result = try ScriptInterfaceExtractor(app: manifest.identifier, module: name).extract(sources: sources)
          for warning in result.warnings { FileHandle.standardError.write(Data("hsr-package: note: \(warning)\n".utf8)) }
          extracted = result.interface
        }
        if let generated {
          guard generated.module == name else { throw PackageCommandError.generatedModule(generated.module, name) }
          extracted.groups += generated.groups
          extracted.functions += generated.functions
          extracted.types += generated.types
          try HSRScriptInterfaceRules.validateForPackaging(extracted)
        }
        for (group, summary) in manifest.toolGroups ?? [:] {
          guard let index = extracted.groups.firstIndex(where: { $0.name == group }) else {
            throw PackageCommandError.unknownGroup(group)
          }
          extracted.groups[index].summary = summary
        }
        interface = extracted
        let grouped = extracted.functions.filter { $0.group != nil }.count
        print("\(name): \(extracted.functions.count) functions (\(grouped) in \(extracted.groups.count) groups), \(extracted.types.count) types")
      }
    }
    let phone = try module(manifest.phoneUI, base?.ui?.phone)
    let desktop = try module(manifest.desktopUI, base?.ui?.desktop)
    let package = HSRAppPackage(
      id: manifest.identifier, name: manifest.name, version: version, summary: manifest.summary,
      description: try text(manifest.description) ?? "", category: manifest.category,
      isInternal: manifest.internal == true, build: Self.buildNumber(),
      icon: try manifest.icon.map { name in
        guard let url = file(name) else { throw PackageCommandError.missingFile(name) }
        return try Data(contentsOf: url)
      },
      ui: phone == nil && desktop == nil ? nil : .init(phone: phone, desktop: desktop),
      plugin: try module(manifest.plugin, base?.plugin), helper: try module(manifest.helper, base?.helper),
      skill: try text(manifest.skill), module: manifest.module, coreTools: manifest.coreTools, hostTools: manifest.hostTools,
      versionControl: manifest.versionControl.map { .init(system: $0.system, name: $0.name) },
      scriptInterface: interface)
    try package.validate()
    let output = URL(filePath: options["output"] ?? "\(manifest.identifier)-\(version).hsr")
    guard output.pathExtension == HSRAppPackage.fileExtension else { throw PackageCommandError.extensionNeeded(output.path) }
    try KtenEncoder().encode(package).write(to: output, options: .atomic)
    print("\(output.lastPathComponent): \(package.id) \(package.version) b\(package.build ?? "")")
  }

  /// The Swift files of the folders named `module` in `roots`, each with
  /// its text; a folder that is a link is followed.
  static func scriptAPI(module: String, roots: [URL]) throws -> [(path: String, text: String)] {
    var files: [URL] = []
    for root in roots {
      let folder = root.appending(path: module, directoryHint: .isDirectory).resolvingSymlinksInPath()
      var isDirectory: ObjCBool = false
      guard FileManager.default.fileExists(atPath: folder.path(percentEncoded: false), isDirectory: &isDirectory),
        isDirectory.boolValue
      else { continue }
      let found = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? []
      files += found.filter { $0.pathExtension == "swift" }.sorted { $0.path < $1.path }
    }
    return try files.map { ($0.path(percentEncoded: false), try String(contentsOf: $0, encoding: .utf8)) }
  }

  /// The time of packaging, to the minute, in UTC: `202611291547`.
  static func buildNumber() -> String {
    Date.now.formatted(
      Date.VerbatimFormatStyle(
        format: "\(year: .defaultDigits)\(month: .twoDigits)\(day: .twoDigits)\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased))\(minute: .twoDigits)",
        timeZone: .gmt, calendar: Calendar(identifier: .gregorian)))
  }
}

/// A command line `hsr-package` cannot use.
enum PackageCommandError: Error, CustomStringConvertible {
  case usage
  case missingFile(String)
  case missingModule(String)
  case extensionNeeded(String)
  case noVersion
  case unknownGroup(String)
  case generatedModule(String, String)

  var description: String {
    switch self {
    case .usage:
      """
      usage: hsr-package <App folder> [--output <file.hsr>] [--built <folder>] [--from <old.hsr>] [--patch <number>] | --plan
             hsr-package build-apps <Kit folder> [--jobs N] [App folder names ...]
             hsr-package render-icons <Kit folder> [App ids ...]
      """
    case .missingFile(let name): "\(name) is not in the App folder or the build's folder."
    case .missingModule(let name): "The module \(name) is not in the App folder or the build's folder, and no --from package has it."
    case .extensionNeeded(let path): "\(path) must end in .hsr."
    case .noVersion: "App.klist needs a Version, or HarmonyRelease for one of Harmony's own Apps."
    case .unknownGroup(let name): "App.klist's ToolGroups names \(name), which the script API does not declare."
    case .generatedModule(let found, let wanted): "The generated interface is for \(found), not the App's module \(wanted)."
    }
  }
}

do {
  let arguments = Array(CommandLine.arguments.dropFirst())
  switch arguments.first {
  case "build-apps":
    try await AppBuild.run(Array(arguments.dropFirst()))
  case "render-icons":
    try AppBuild.renderIcons(Array(arguments.dropFirst()))
  default:
    try PackageCommand.run(arguments)
  }
} catch {
  #log(.error, "App packaging failed", in: "harmony.hsr.package") { "error" => error }
  FileHandle.standardError.write(Data("hsr-package: \(error)\n".utf8))
  exit(1)
}

import Foundation
import PackagePlugin

/// Puts the package scripts are compiled against into `HSRScriptPackage`
/// (PLUGIN_ARCHITECTURE.md, Loading modules): the script SDK's files of
/// `HarmonyHSR`, Kten, which encodes HSR's calls, and ICU's reduced data. They
/// are the files this build compiles, so a program and its scripts never
/// speak different versions of HSR's calls.
@main
struct HSRScriptPackageGenerator: BuildToolPlugin {
  func createBuildCommands(context: PluginContext, target: any Target) throws -> [Command] {
    guard let sdk = try context.package.targets(named: ["HarmonyHSR"]).first as? SwiftSourceModuleTarget else {
      throw GeneratorError.missing("the HarmonyHSR target")
    }
    guard let package = context.package.dependencies.first(where: { $0.package.displayName.lowercased() == "kten" })?.package,
      case let kten = try package.targets(named: ["Kten", "KtenCore"]).compactMap({ $0 as? SwiftSourceModuleTarget }),
      kten.count == 2
    else { throw GeneratorError.missing("the Kten and KtenCore targets") }
    let icu = context.package.directoryURL.appending(path: "ScriptSupport/HSRICUData")
    let modules: [(name: String, folder: URL, files: [URL])] = [
      // Only the folder's own files: its subfolders are Apps' plugins.
      (
        "HarmonyHSR", sdk.directoryURL,
        sdk.sourceFiles(withSuffix: "swift").map(\.url)
          .filter { $0.deletingLastPathComponent().standardizedFileURL == sdk.directoryURL.standardizedFileURL }
      ),
      ("HSRICUData", icu, ["HSRICUData.c", "include/HSRICUData.h"].map { icu.appending(path: $0) }),
    ] + kten.map { ($0.name, $0.directoryURL, $0.sourceFiles(withSuffix: "swift").map(\.url)) }
    let output = context.pluginWorkDirectoryURL.appending(path: "HSRScriptPackageFiles.swift")
    let groups = modules.map { module in
      [module.name, Self.path(module.folder)] + module.files.map(Self.path)
    }
    return [
      .buildCommand(
        displayName: "Packing the script package",
        executable: try context.tool(named: "hsr-script-package").url,
        arguments: [Self.path(output)] + groups.joined(separator: ["--"]),
        inputFiles: modules.flatMap(\.files),
        outputFiles: [output]
      )
    ]
  }

  private static func path(_ url: URL) -> String {
    let path = url.path(percentEncoded: false)
    return path.hasSuffix("/") ? String(path.dropLast()) : path
  }
}

enum GeneratorError: Error, CustomStringConvertible {
  case missing(String)

  var description: String {
    switch self {
    case .missing(let what): "the script package cannot be packed: \(what) was not found"
    }
  }
}

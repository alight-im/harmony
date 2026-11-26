import Foundation
import PackagePlugin

/// Generates the tool list from the script SDK's sources (the `HarmonyHSR`
/// target) before `HSRToolList` compiles, so the list always matches the API
/// scripts call (PLUGIN_ARCHITECTURE.md, Tool discovery).
@main
struct HSRToolListGenerator: BuildToolPlugin {
  func createBuildCommands(context: PluginContext, target: any Target) throws -> [Command] {
    guard let sdk = try context.package.targets(named: ["HarmonyHSR"]).first as? SwiftSourceModuleTarget else {
      return []
    }
    let sources = sdk.sourceFiles(withSuffix: "swift").map(\.url)
    let output = context.pluginWorkDirectoryURL.appending(path: "HSRToolCatalog.swift")
    return [
      .buildCommand(
        displayName: "Generating the HSR tool list",
        executable: try context.tool(named: "hsr-tool-list").url,
        arguments: [output.path(percentEncoded: false)] + sources.map { $0.path(percentEncoded: false) },
        inputFiles: sources,
        outputFiles: [output]
      )
    ]
  }
}

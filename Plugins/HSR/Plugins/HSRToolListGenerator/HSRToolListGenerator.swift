import Foundation
import PackagePlugin

/// Generates the tool list before `HSRToolList` compiles, so it always
/// matches the API scripts call (PLUGIN_ARCHITECTURE.md, Tool discovery):
/// the script SDK's functions from the `HarmonyHSR` sources, and every AWS
/// operation's tool from the pinned models (AWSModels/) as a Kten resource.
@main
struct HSRToolListGenerator: BuildToolPlugin {
  func createBuildCommands(context: PluginContext, target: any Target) throws -> [Command] {
    guard let sdk = try context.package.targets(named: ["HarmonyHSR"]).first as? SwiftSourceModuleTarget else {
      return []
    }
    let sources = sdk.sourceFiles(withSuffix: "swift").map(\.url)
    let output = context.pluginWorkDirectoryURL.appending(path: "HSRToolCatalog.swift")
    let models = context.package.directoryURL.appending(path: "AWSModels", directoryHint: .isDirectory)
    let modelFiles = (FileManager.default.enumerator(at: models, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? [])
      .filter { !$0.hasDirectoryPath }
    let awsTools = context.pluginWorkDirectoryURL.appending(path: "AWSTools.kten")
    return [
      .buildCommand(
        displayName: "Generating the HSR tool list",
        executable: try context.tool(named: "hsr-tool-list").url,
        arguments: [output.path(percentEncoded: false)] + sources.map { $0.path(percentEncoded: false) },
        inputFiles: sources,
        outputFiles: [output]
      ),
      .buildCommand(
        displayName: "Generating the AWS tools from the pinned models",
        executable: try context.tool(named: "hsr-aws-codegen").url,
        arguments: ["tools", models.path(percentEncoded: false), awsTools.path(percentEncoded: false)],
        inputFiles: modelFiles,
        outputFiles: [awsTools]
      ),
    ]
  }
}

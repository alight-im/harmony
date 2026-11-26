import PackagePlugin

/// Runs `harmony-error-check` over a target's Swift sources before the target
/// compiles. A swallowed error is a build error (AGENTS.md, Errors). The
/// check's output is a Swift file holding only a comment, compiled into the
/// target, so the check runs whenever a source changes.
@main
struct HarmonyErrorHandling: BuildToolPlugin {
  func createBuildCommands(context: PluginContext, target: any Target) throws -> [Command] {
    guard let target = target as? SwiftSourceModuleTarget else { return [] }
    let sources = target.sourceFiles(withSuffix: "swift").map(\.url)
    let stamp = context.pluginWorkDirectoryURL.appending(path: "\(target.name)ErrorHandlingChecked.swift")
    return [
      .buildCommand(
        displayName: "Checking \(target.name) for swallowed errors",
        executable: try context.tool(named: "harmony-error-check").url,
        arguments: [stamp.path(percentEncoded: false)] + sources.map { $0.path(percentEncoded: false) },
        inputFiles: sources,
        outputFiles: [stamp]
      )
    ]
  }
}

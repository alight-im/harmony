import Foundation

/// Builds `harmony-tunnel` from the checkout's tunnel package, optimized, with
/// the `swift` on `PATH`: the tunnel has no UI, so any Swift toolchain for the
/// platform builds it.
public struct TunnelBuild: Sendable {
  /// The tunnel's executable product.
  public static let product = "harmony-tunnel"

  let workspace: HarmonyWorkspace
  /// SwiftPM's `--scratch-path`; the package's own `.build` when nil.
  let scratchPath: URL?
  let console: Console

  public init(workspace: HarmonyWorkspace = .locate(), scratchPath: URL? = nil, console: Console = .standard) {
    self.workspace = workspace
    self.scratchPath = scratchPath
    self.console = console
  }

  /// Builds the executable and answers where it is.
  public func build() async throws -> URL {
    var arguments = ["build", "-c", BuildConfiguration.release.rawValue, "--product", Self.product]
    if let scratchPath { arguments += ["--scratch-path", scratchPath.path(percentEncoded: false)] }
    console("tunnel: swift \(arguments.joined(separator: " "))")
    try await ProcessRunner.stream(Command(executable: "swift", arguments: arguments, directory: workspace.tunnel), to: console)
    let lines = try await ProcessRunner.output(
      of: Command(executable: "swift", arguments: arguments + ["--show-bin-path"], directory: workspace.tunnel))
    // SwiftPM can print a notice before the path on the same line
    // ("Another instance of SwiftPM … is already running …"), so the path is
    // read from where the build folder begins.
    var root = (scratchPath ?? workspace.tunnel).path(percentEncoded: false)
    if root.hasSuffix("/") { root.removeLast() }
    guard let line = lines.last, let start = line.range(of: root, options: .backwards)?.lowerBound else {
      throw ToolError.artifactMissing("the tunnel's build directory (swift build printed \(lines.last ?? "nothing"))")
    }
    #if os(Windows)
      let name = Self.product + ".exe"
    #else
      let name = Self.product
    #endif
    let executable = URL(filePath: String(line[start...]), directoryHint: .isDirectory)
      .appending(path: name, directoryHint: .notDirectory)
    guard FileManager.default.isExecutableFile(atPath: executable.path(percentEncoded: false)) else {
      throw ToolError.artifactMissing("the executable \(executable.path(percentEncoded: false))")
    }
    return executable
  }
}

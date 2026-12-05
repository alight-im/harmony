import Foundation
import HSRAWSCodegen
import HSRAppManifest
import HSRAppPackage
import Kten

/// Builds Harmony's own Apps for publication. The manifest supplies both the
/// products to compile and the files to package, including generated APIs.
enum AppBuild {
  /// Refreshes the 512 px PNG assets used by the manifests from their
  /// Icon Composer documents. This is separate from packaging on Linux.
  static func renderIcons(_ arguments: [String]) throws {
    guard let path = arguments.first else { throw PackageCommandError.usage }
    let icons = URL(filePath: path, directoryHint: .isDirectory).appending(path: "Icons", directoryHint: .isDirectory)
    let files = FileManager.default
    let ids = arguments.count > 1 ? Array(arguments.dropFirst()) : try files.contentsOfDirectory(
      at: icons, includingPropertiesForKeys: nil, options: .skipsHiddenFiles
    ).filter { $0.pathExtension == "icon" }.map { $0.deletingPathExtension().lastPathComponent }.sorted()
    let tools = BuildTools(environment: ProcessInfo.processInfo.environment.filter { !$0.value.isEmpty })
    let ictool: URL
    if tools.environment["HARMONY_ICTOOL_EXECUTABLE"] != nil {
      ictool = try tools.executable("ictool", override: "HARMONY_ICTOOL_EXECUTABLE")
    } else {
      let selected = try BuildTools.run(tools.executable("xcode-select"), ["--print-path"], capture: true)
      let developer = URL(filePath: selected.trimmingCharacters(in: .whitespacesAndNewlines), directoryHint: .isDirectory)
      ictool = developer.deletingLastPathComponent().appending(path: "Applications/Icon Composer.app/Contents/Executables/ictool")
      guard files.isExecutableFile(atPath: ictool.path) else {
        throw AppBuildError.missingTool("Icon Composer in the selected Xcode (set HARMONY_ICTOOL_EXECUTABLE)")
      }
    }
    for id in ids {
      guard HSRAppPackage.isValidID(id) else { throw AppBuildError.invalidName(id) }
      let png = icons.appending(path: "\(id).png")
      try BuildTools.run(ictool, [
        icons.appending(path: "\(id).icon").path, "--export-image", "--output-file", png.path,
        "--platform", "iOS", "--rendition", "Default", "--width", "512", "--height", "512", "--scale", "1",
      ])
      let size = try png.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
      print("\(png.lastPathComponent) \(size) bytes")
    }
  }

  static func run(_ arguments: [String], environment: [String: String] = ProcessInfo.processInfo.environment) async throws {
    guard let path = arguments.first else { throw PackageCommandError.usage }
    var selected = arguments.dropFirst()
    let jobs: Int?
    if selected.first == "--jobs" {
      guard let text = selected.dropFirst().first, let count = Int(text), count > 0 else {
        throw AppBuildError.jobs
      }
      jobs = count
      selected = selected.dropFirst(2)
    } else {
      jobs = nil
    }
    guard !selected.contains(where: { $0.hasPrefix("--") }) else { throw PackageCommandError.usage }
    let kit = URL(filePath: path, directoryHint: .isDirectory).standardizedFileURL.resolvingSymlinksInPath()
    let apps = kit.appending(path: "Apps", directoryHint: .isDirectory)
    let settings = environment.filter { !$0.value.isEmpty }
    let files = FileManager.default
    let scratch = settings["HARMONY_WASM_SCRATCH"].map {
      URL(filePath: $0, directoryHint: .isDirectory).standardizedFileURL.resolvingSymlinksInPath()
    } ?? files.temporaryDirectory.appending(path: "harmony-apps-\(UUID().uuidString)")
    let root = kit.appending(path: "../../../..").standardizedFileURL
    let checkout = files.fileExists(atPath: root.appending(path: "AGENTS.md").path) ? root : kit
    guard !scratch.pathComponents.starts(with: checkout.pathComponents) else { throw AppBuildError.scratch }
    let built = scratch.appending(path: "built", directoryHint: .isDirectory)
    try files.createDirectory(at: built, withIntermediateDirectories: true)
    print("Writing Apps to \(scratch.path)")
    let from = settings["HARMONY_APPS_FROM"].map { URL(filePath: $0, directoryHint: .isDirectory) }
    let rebuild = Set((settings["HARMONY_APPS_REBUILD"] ?? "").split(whereSeparator: \.isWhitespace).map(String.init))
    let named = !selected.isEmpty
    let names = named ? Array(selected) : try files.contentsOfDirectory(
      at: apps, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles
    ).filter { try $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true }.map(\.lastPathComponent).sorted()

    var compiler: WasmToolchain?
    for name in names {
      guard HSRAppPackage.isValidID(name) else { throw AppBuildError.invalidName(name) }
      let folder = apps.appending(path: name, directoryHint: .isDirectory)
      let manifest = try HSRAppManifest(folder: folder)
      if manifest.internal == true && !named { continue }
      guard HSRAppPackage.isValidID(manifest.identifier) else { throw HSRAppPackageError.invalidID(manifest.identifier) }
      var options = [folder.path, "--built", built.path, "--output", scratch.appending(path: "\(name).hsr").path]
      if let patch = settings["HARMONY_RELEASE_PATCH"] { options += ["--patch", patch] }
      var reuse: Set<String> = []
      if let base = from?.appending(path: "\(manifest.identifier).hsr"), files.fileExists(atPath: base.path) {
        options += ["--from", base.path]
        // A previous build may have left modules in scratch. Reuse exactly
        // the selected package's bytes without deleting those files.
        reuse = Set(manifest.moduleFiles).subtracting(rebuild)
      }
      for file in manifest.moduleFiles where !reuse.contains(file) {
        let product = try WasmProduct(file: file, kit: kit, scratch: scratch, jobs: jobs)
        let toolchain = try compiler ?? WasmToolchain(environment: settings)
        compiler = toolchain
        try toolchain.build(product, to: built.appending(path: file))
      }
      if manifest.module == "HSRAWS" {
        let models = kit.deletingLastPathComponent().appending(path: "HSR/AWSModels", directoryHint: .isDirectory)
        let generator = AWSCodegen(store: try AWSModelStore(directory: models))
        let services = try await generator.services(generator.store.serviceNames())
        let interface = AWSCodegen.interface(module: "HSRAWS", services: services)
        try KtenEncoder().encode(interface).write(to: built.appending(path: "HSRAWS.interface"), options: .atomic)
      }
      try PackageCommand.run(options, reuse: reuse)
    }
  }
}

enum AppBuildError: Error, CustomStringConvertible {
  case jobs
  case scratch
  case binaryDirectory
  case invalidName(String)
  case missingTool(String)
  case compiler(String)
  case command(String, Int32)

  var description: String {
    switch self {
    case .jobs: "Give --jobs a positive number of parallel compiler jobs."
    case .scratch: "Set HARMONY_WASM_SCRATCH to a folder outside the checkout."
    case .binaryDirectory: "SwiftPM did not report a single absolute output folder. Check swift build --show-bin-path."
    case .invalidName(let name): "Expected an App ID, folder name or .wasm file name, received \(name)."
    case .missingTool(let name): "Cannot run \(name). Check the configured executable and PATH."
    case .compiler(let version): "The WebAssembly SDK requires Swift 6.4.2. The selected compiler reports \(version)."
    case .command(let tool, let status): "\(tool) exited with status \(status). Check the diagnostics above."
    }
  }
}

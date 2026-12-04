#if os(macOS) || os(Linux)
import Foundation
import KwiftLog

/// Compiles only the submitted Swift script with SwiftPM's debug settings.
/// The HSR SDK source is copied to the cache once and SwiftPM keeps its object
/// files there, so plugin code is not rebuilt for every operation.
public actor HSRScriptCompiler {
  /// The Swift version scripts compile with: their WebAssembly SDK's.
  static let swiftVersion = "6.4.2"
  private static let wasmSDK = "swift-\(swiftVersion)-RELEASE_wasm"
  private let packageDirectory: URL
  let buildDirectory: URL
  private let swiftExecutable: URL?
  /// Where the installed Apps whose modules scripts import are.
  let pluginDirectories: [URL]
  /// The installed Apps' interfaces by file, with the size and time they
  /// were read at (``installedInterfaces()``).
  var interfaceCache: [String: (stamp: String, interface: HSRInstalledApps.Interface?)] = [:]
  private let setupError: HSRScriptCompilerError?
  private var building = false
  private var waiters: [CheckedContinuation<Void, Never>] = []
  /// Scripts' compiled modules, by ``hash(_:)`` of their source: a script
  /// run again skips reading its 27 MB module and compiling it.
  private var parsedModules: [String: (source: String, module: HSRWasmModule)] = [:]
  /// Keys of ``parsedModules``, from the least to the most recently used.
  private var parsedOrder: [String] = []
  /// The most compiled script modules kept: Winch's machine code, or
  /// Cranelift's mapped from the disk cache once it is there.
  public static let maximumParsedModules = 4

  /// One shared compiler keeps SwiftPM's incremental cache and build lock for
  /// all Work calls in this app process.
  public static let shared = HSRScriptCompiler()

  public init(cacheDirectory: URL? = nil, swiftExecutable: URL? = nil, pluginDirectories: [URL]? = nil) {
    self.pluginDirectories = pluginDirectories ?? HSRInstalledApps.directories
    let cache = cacheDirectory ?? Self.cacheDirectory()
    packageDirectory = (cache ?? URL.temporaryDirectory.appending(path: "Harmony/HSR"))
      .appending(path: "SwiftScript")
    buildDirectory = packageDirectory.appending(path: ".build")
    var lookupFailure: HSRScriptCompilerError?
    if let swiftExecutable {
      self.swiftExecutable = swiftExecutable
    } else {
      do {
        self.swiftExecutable = try Self.findSwift()
      } catch {
        self.swiftExecutable = nil
        lookupFailure = .swiftLookupFailed("\(error)")
      }
    }
    if cache == nil { setupError = .cacheUnavailable }
    else if let lookupFailure { setupError = lookupFailure }
    else if self.swiftExecutable == nil { setupError = .swiftUnavailable }
    else { setupError = nil }
  }

  /// The compiled module of a script, ready to run: built with
  /// ``compile(_:timeoutSeconds:)`` and compiled for the engine once, then
  /// kept, so running the same script again neither reads nor compiles it
  /// (PLUGIN_ARCHITECTURE.md, Loading modules). Every run still instantiates
  /// it afresh.
  public func module(for source: String, timeoutSeconds: Int64 = 600) async throws -> HSRWasmModule {
    let key = Self.hash(source)
    if let parsed = parsedModules[key], parsed.source == source {
      parsedOrder.removeAll { $0 == key }
      parsedOrder.append(key)
      // Cranelift's build replaces Winch's once it is on disk.
      if let optimized = parsed.module.optimized() {
        parsedModules[key] = (source, optimized)
        return optimized
      }
      return parsed.module
    }
    let bytes = try await compile(source, timeoutSeconds: timeoutSeconds)
    let module = try await Self.parse(bytes)
    parsedModules[key] = (source, module)
    parsedOrder.removeAll { $0 == key }
    parsedOrder.append(key)
    while parsedOrder.count > Self.maximumParsedModules {
      parsedModules.removeValue(forKey: parsedOrder.removeFirst())
    }
    return module
  }

  /// Compiles a module for the engine off the compiler's actor, so other
  /// scripts' compiles do not wait for it.
  @concurrent
  private static func parse(_ bytes: Data) async throws -> HSRWasmModule {
    try HSRWasmModule(bytes: bytes)
  }

  /// Builds a script to a standalone WASI module, using `-Onone`.
  ///
  /// A script this program already built answers from the module cache at
  /// ``buildDirectory``/modules: no build slot, no compiler process, so a
  /// repeat finishes in the time a module takes to load and run. A new
  /// script with a ready base takes the fast path — one `swiftc` — and
  /// several of those run side by side: the build slot is only for the
  /// SwiftPM build that prepares the prebuilt modules, which rewrites
  /// everything they consist of.
  public func compile(_ source: String, timeoutSeconds: Int64 = 600) async throws -> Data {
    if let setupError { throw setupError }
    guard source.utf8.count <= Self.maximumSourceBytes else {
      throw HSRScriptCompilerError.sourceTooLarge(source.utf8.count)
    }
    let stamp = Self.hash(Self.buildStamp)
    // A script importing installed Apps' modules (`import HSRCairn`) links
    // them, each written from its App's interface and compiled the first
    // time a script needs it (PLUGIN_ARCHITECTURE.md, Script interfaces).
    // The modules' sources are part of the cache key: an App updated since
    // gives the same script a new module.
    let appModules = try appModules(importedBy: source)
    let key = Self.hash(source + appModules.map { "\n\($0.moduleName) \(Self.hash($0.source))" }.joined())
    let store = modulesDirectory.appending(path: stamp, directoryHint: .isDirectory)
    let wasm = store.appending(path: "\(key).wasm")
    let swift = store.appending(path: "\(key).swift")
    if let cached = Self.cachedModule(wasm: wasm, swift: swift, source: source) { return cached }

    if !appModules.isEmpty {
      if !Self.stampIsReady(buildDirectory.appending(path: "base-ready")) {
        _ = try await compile(Self.placeholderSource, timeoutSeconds: timeoutSeconds)
      }
      // Under the build slot: two scripts needing the same module build it once.
      let extra = try await withPackage(timeoutSeconds: timeoutSeconds) {
        var extra = HSRScriptExtraModules()
        var folders: [String: URL] = [:]
        for module in appModules {
          let built = try await appModule(
            module, dependencies: module.dependencies.compactMap { folders[$0] }, timeoutSeconds: timeoutSeconds)
          folders[module.moduleName] = built.folder
          extra.add(built)
        }
        return extra
      }
      guard let direct = try directBuild(source: source, extra: extra) else { throw HSRScriptCompilerError.appModulesNeedSDK }
      let work = store.appending(path: "\(key).\(UUID().uuidString).work", directoryHint: .isDirectory)
      let main = work.appending(path: "main.swift")
      try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
      try source.write(to: main, atomically: true, encoding: .utf8)
      try await run(
        direct.executable, direct.arguments(main, work.appending(path: "HarmonyScript.wasm")),
        timeoutSeconds: timeoutSeconds, log: work.appending(path: "compiler.log"))
      return try publish(work: work, wasm: wasm, swift: swift, source: source)
    }

    // The prebuilt HSR modules stay as built for this program (its
    // ``buildStamp``): while `base-ready` holds the stamp, scripts link
    // against them and nothing else is looked at, so editing the sources
    // never makes a script wait. A new install prepares them again
    // (`harmony-tunnel --prepare-scripts`); `base-ready` is written only
    // after a successful base build, so a failed one is never linked.
    let baseReady = buildDirectory.appending(path: "base-ready")
    let ready = Self.stampIsReady(baseReady)
    if ready, let direct = try directBuild(source: source) {
      // One work folder per call: even identical scripts compiled at the
      // same time share nothing, and the last to publish wins the cache.
      let work = store.appending(path: "\(key).\(UUID().uuidString).work", directoryHint: .isDirectory)
      let main = work.appending(path: "main.swift")
      try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
      try source.write(to: main, atomically: true, encoding: .utf8)
      try await run(
        direct.executable, direct.arguments(main, work.appending(path: "HarmonyScript.wasm")),
        timeoutSeconds: timeoutSeconds, log: work.appending(path: "compiler.log"))
      return try publish(work: work, wasm: wasm, swift: swift, source: source)
    }

    return try await withPackage(timeoutSeconds: timeoutSeconds) {
      try await buildPackage(
        source: source, stamp: stamp, key: key, store: store, wasm: wasm, swift: swift, timeoutSeconds: timeoutSeconds)
    }
  }

  /// Builds a script through the script package, or straight against its
  /// modules when another compiler prepared them meanwhile. Only under
  /// ``withPackage(timeoutSeconds:_:)``: it rewrites the package's `main.swift`.
  private func buildPackage(
    source: String, stamp: String, key: String, store: URL, wasm: URL, swift: URL, timeoutSeconds: Int64
  ) async throws -> Data {
    let baseReady = buildDirectory.appending(path: "base-ready")
    // A concurrent direct build may have published this module meanwhile.
    if let cached = Self.cachedModule(wasm: wasm, swift: swift, source: source) { return cached }
    if Self.stampIsReady(baseReady), let direct = try directBuild(source: source) {
      // The base turned out ready after all: the fast path, under the slot.
      let work = store.appending(path: "\(key).\(UUID().uuidString).work", directoryHint: .isDirectory)
      let main = work.appending(path: "main.swift")
      try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
      try source.write(to: main, atomically: true, encoding: .utf8)
      try await run(
        direct.executable, direct.arguments(main, work.appending(path: "HarmonyScript.wasm")),
        timeoutSeconds: timeoutSeconds, log: work.appending(path: "compiler.log"))
      return try publish(work: work, wasm: wasm, swift: swift, source: source)
    }

    // The modules a script links against are stale or missing, or the fast
    // path has nothing to link against: SwiftPM builds them, and the script
    // with them. A base that is ready but unlinkable (no SDK, no swiftc)
    // keeps its stamp: the build below produces the script's module anyway.
    if !Self.stampIsReady(baseReady) {
      try pruneModules(keeping: stamp)
      try pruneOtherConfigurations()
      try preparePackage()
      if FileManager.default.fileExists(atPath: baseReady.path(percentEncoded: false)) {
        try FileManager.default.removeItem(at: baseReady)
      }
    }
    let mainURL = packageDirectory.appending(path: "Sources/HarmonyScript/main.swift")
    try FileManager.default.createDirectory(at: mainURL.deletingLastPathComponent(), withIntermediateDirectories: true)
    try source.write(to: mainURL, atomically: true, encoding: .utf8)
    try await run(
      swiftExecutable, packageBuildArguments, timeoutSeconds: timeoutSeconds,
      log: packageDirectory.appending(path: "compiler.log"))
    guard let built = Self.findModule(in: buildDirectory.appending(path: Self.productsFolder, directoryHint: .isDirectory))
    else { throw HSRScriptCompilerError.moduleMissing }
    try Data(Self.buildStamp.utf8).write(to: baseReady)
    return try publish(
      work: built.deletingLastPathComponent(), wasm: wasm, swift: swift, source: source,
      moduleName: built.lastPathComponent, cleaningWork: false)
  }

  /// Compiled modules, one folder per ``buildStamp``: modules a different
  /// program build produced do not apply.
  private var modulesDirectory: URL {
    buildDirectory.appending(path: "modules", directoryHint: .isDirectory)
  }

  /// ``hash(_:)`` for the compiler's extensions.
  static func hashText(_ value: String) -> String { hash(value) }

  /// A stable short name for `value`, used for cache keys: FNV-1a, which
  /// differs across programs and sources where a plain hash would not.
  private static func hash(_ value: String) -> String {
    var hash: UInt64 = 0xcbf2_9ce4_8422_2325
    for byte in value.utf8 {
      hash ^= UInt64(byte)
      hash &*= 0x0000_0100_0000_01b3
    }
    return String(hash, radix: 16)
  }

  /// The module cache's answer for `key`, when it holds a module built from
  /// exactly this source.
  private static func cachedModule(wasm: URL, swift: URL, source: String) -> Data? {
    do {
      guard FileManager.default.fileExists(atPath: wasm.path(percentEncoded: false)),
        FileManager.default.fileExists(atPath: swift.path(percentEncoded: false))
      else { return nil }
      guard try String(contentsOf: swift, encoding: .utf8) == source else { return nil }
      let bytes = try Data(contentsOf: wasm)
      return bytes.count <= HSRWasmModule.maximumModuleBytes ? bytes : nil
    } catch {
      #log(.warning, "cached script module not read; it is built again", in: "harmony.hsr.scripts") {
        "file" => wasm.lastPathComponent
        "error" => error
      }
      return nil
    }
  }

  /// Whether `base-ready` holds this program's stamp.
  private static func stampIsReady(_ baseReady: URL) -> Bool {
    do {
      guard FileManager.default.fileExists(atPath: baseReady.path(percentEncoded: false)) else { return false }
      return try String(contentsOf: baseReady, encoding: .utf8) == buildStamp
    } catch {
      #log(.warning, "script base stamp not read; the base is built again", in: "harmony.hsr.scripts") {
        "error" => error
      }
      return false
    }
  }

  /// Removes module caches of other program builds.
  private func pruneModules(keeping stamp: String) throws {
    guard FileManager.default.fileExists(atPath: modulesDirectory.path(percentEncoded: false)) else { return }
    for entry in try FileManager.default.contentsOfDirectory(at: modulesDirectory, includingPropertiesForKeys: nil)
    where entry.lastPathComponent != stamp {
      try FileManager.default.removeItem(at: entry)
    }
  }

  /// Removes prebuilt modules of a configuration scripts no longer link
  /// against (the debug build that preceded ``baseConfiguration``), about
  /// a hundred megabytes.
  private func pruneOtherConfigurations() throws {
    let products = buildDirectory.appending(path: Self.productsFolder, directoryHint: .isDirectory)
      .deletingLastPathComponent()
    guard FileManager.default.fileExists(atPath: products.path(percentEncoded: false)) else { return }
    for entry in try FileManager.default.contentsOfDirectory(at: products, includingPropertiesForKeys: nil)
    where entry.lastPathComponent != URL(filePath: Self.productsFolder).lastPathComponent {
      try FileManager.default.removeItem(at: entry)
    }
  }

  /// Keeps one program build's modules bounded: the newest
  /// ``maximumCachedModules`` stay, and abandoned work folders go (a live
  /// build keeps its folder's modification time fresh).
  private static let maximumCachedModules = 64
  private static let abandonedWorkSeconds: TimeInterval = 900

  private static func pruneEntries(in store: URL) throws {
    let entries = try FileManager.default.contentsOfDirectory(
      at: store, includingPropertiesForKeys: [.contentModificationDateKey])
    func modified(_ entry: URL) throws -> Date {
      try entry.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate ?? .distantPast
    }
    let stale = Date().addingTimeInterval(-abandonedWorkSeconds)
    for entry in entries where entry.pathExtension == "work" {
      if try modified(entry) < stale {
        try FileManager.default.removeItem(at: entry)
      }
    }
    let cached = entries.filter { $0.pathExtension == "wasm" }
    guard cached.count > maximumCachedModules else { return }
    let dated = try cached.map { entry -> (url: URL, date: Date) in
      (entry, try modified(entry))
    }.sorted { $0.date < $1.date }
    for entry in dated.prefix(cached.count - maximumCachedModules) {
      try FileManager.default.removeItem(at: entry.url)
      let source = entry.url.deletingPathExtension().appendingPathExtension("swift")
      if FileManager.default.fileExists(atPath: source.path(percentEncoded: false)) {
        try FileManager.default.removeItem(at: source)
      }
    }
  }

  /// Moves a built module into the cache with the source it was built from,
  /// and answers its bytes. `cleaningWork` removes the work folder the
  /// module was built in; SwiftPM's products folder it is false for.
  private func publish(
    work: URL, wasm: URL, swift: URL, source: String, moduleName: String = "HarmonyScript.wasm",
    cleaningWork: Bool = true
  ) throws -> Data {
    try FileManager.default.createDirectory(at: wasm.deletingLastPathComponent(), withIntermediateDirectories: true)
    let built = work.appending(path: moduleName)
    if FileManager.default.fileExists(atPath: wasm.path(percentEncoded: false)) {
      try FileManager.default.removeItem(at: wasm)
    }
    try FileManager.default.moveItem(at: built, to: wasm)
    try source.write(to: swift, atomically: true, encoding: .utf8)
    let bytes = try Data(contentsOf: wasm)
    guard bytes.count <= HSRWasmModule.maximumModuleBytes else {
      throw HSRScriptCompilerError.moduleTooLarge(bytes.count)
    }
    if cleaningWork, FileManager.default.fileExists(atPath: work.path(percentEncoded: false)) {
      try FileManager.default.removeItem(at: work)
    }
    try Self.pruneEntries(in: wasm.deletingLastPathComponent())
    return bytes
  }

  /// This program's build: its executable's path, size and modification
  /// time, which an install keeps (a copy keeps both) and a new build
  /// changes. When they cannot be read, a stamp of this launch, so the
  /// modules are prepared once per launch.
  static let buildStamp: String = {
    guard let executable = Bundle.main.executableURL else { return "launch \(UUID().uuidString)" }
    do {
      let values = try executable.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
      let modified = values.contentModificationDate?.timeIntervalSince1970 ?? 0
      return "\(executable.lastPathComponent) \(values.fileSize ?? 0) \(modified)"
    } catch {
      return "launch \(UUID().uuidString) (\(error))"
    }
  }()

  /// Builds the prebuilt modules scripts link against now, when they are
  /// missing or stale (a new SDK or runtime), so the first script a person
  /// sends takes the fast path instead of waiting for SwiftPM's whole build.
  public func warmUp() async throws {
    _ = try await compile(Self.placeholderSource)
  }

  /// The script that prepares the script package without doing anything.
  static let placeholderSource = "// The tunnel prepares the script package.\n"

  public static let maximumSourceBytes = 512 * 1024

  /// What a script's own code is built with: no optimization, which keeps
  /// its `swiftc` call short, and no debug information. `-O` makes a
  /// loop-heavy script about three times faster but adds about 0.45 s to
  /// every new script's compile (PLUGIN_ARCHITECTURE.md, Script speed).
  static let codeSettings = ["-Onone", "-gnone"]

  /// What the prebuilt modules scripts link against (the script SDK and the
  /// plugins) are built with: SwiftPM's release configuration, which
  /// optimizes them whole-module (`-O`, WMO), and no debug information.
  /// They are built once per program build, so this costs a script nothing.
  static let baseConfiguration = "release"
  static let baseSettings = ["-gnone"]

  /// The folder SwiftPM puts the prebuilt modules in.
  static let productsFolder = "out/Products/Release-webassembly-wasm32"

  /// What the script itself is built with besides. A script may import all
  /// of Foundation: ICU's 34 MB of locale data is replaced by an empty
  /// package (`HSRICUData`), and the SDK's own files use FoundationEssentials.
  static let scriptSettings: [String] = []

  /// SwiftPM's build of the whole script package, which also prebuilds the
  /// HSR modules the fast path links against.
  private var packageBuildArguments: [String] {
    [
      "build", "--package-path", packageDirectory.path(percentEncoded: false),
      "--build-path", buildDirectory.path(percentEncoded: false),
      "--swift-sdk", Self.wasmSDK,
      "--configuration", Self.baseConfiguration, "--product", "HarmonyScript",
      "-Xcc", "-D_WASI_EMULATED_SIGNAL",
      "-Xcc", "-D_WASI_EMULATED_MMAN",
      "-Xlinker", "-lwasi-emulated-signal",
      "-Xlinker", "-lwasi-emulated-mman",
      "-Xlinker", "--strip-all",
      // Errors go back to the model as plain text.
      "-Xswiftc", "-no-color-diagnostics",
    ] + Self.baseSettings.flatMap { ["-Xswiftc", $0] }
  }

  /// The one `swiftc` call that compiles and links a script against the
  /// prebuilt HSR modules and the App modules in `extra`; nil when the
  /// prebuilt modules or the WebAssembly SDK are not where SwiftPM put them.
  /// The script's `main.swift` and the module it links to are the caller's,
  /// so direct builds of different scripts share nothing.
  private func directBuild(source: String, extra: HSRScriptExtraModules = HSRScriptExtraModules()) throws -> (
    executable: URL?, arguments: (_ main: URL, _ output: URL) -> [String]
  )? {
    let products = buildDirectory.appending(path: Self.productsFolder, directoryHint: .isDirectory)
    func responseFile(_ module: String) -> String {
      products.appending(path: "\(module).objlib/args.resp").path(percentEncoded: false)
    }
    guard FileManager.default.fileExists(atPath: responseFile("HarmonyHSR")),
      FileManager.default.fileExists(atPath: responseFile("Kten")),
      FileManager.default.fileExists(atPath: responseFile("HSRICUData")),
      let sdk = Self.wasmSDKRoot(),
      let swiftc = swiftExecutable?.deletingLastPathComponent().appending(path: "swiftc"),
      FileManager.default.isExecutableFile(atPath: swiftc.path(percentEncoded: false))
    else { return nil }
    let wasi = sdk.appending(path: "WASI.sdk").path(percentEncoded: false)
    let resources = sdk.appending(path: "swift.xctoolchain/usr/lib/swift_static").path(percentEncoded: false)
    let objects = ["HarmonyHSR", "Kten", "HSRICUData"]
    return (
      swiftc,
      { main, output in
        var arguments = [
          "-target", "wasm32-unknown-wasip1", "-sdk", wasi, "-sysroot", wasi, "-resource-dir", resources,
          "-I", products.path(percentEncoded: false),
          "-enable-experimental-feature", "Extern",
          "-Xfrontend", "-import-module", "-Xfrontend", "HarmonyHSR",
          "-Xfrontend", "-import-module", "-Xfrontend", "Foundation",
          "-module-name", "HarmonyScript", "-no-color-diagnostics",
          "-Xcc", "-D_WASI_EMULATED_SIGNAL", "-Xcc", "-D_WASI_EMULATED_MMAN",
          main.path(percentEncoded: false),
          "-Xclang-linker", "-resource-dir", "-Xclang-linker", "\(resources)/clang",
          "-static-stdlib", "-Xlinker", "--gc-sections", "-Xlinker", "--strip-all",
          "-Xlinker", "-lwasi-emulated-signal", "-Xlinker", "-lwasi-emulated-mman",
        ]
        arguments += objects.map { "@\(responseFile($0))" }
        arguments += extra.includes.flatMap { ["-I", $0.path(percentEncoded: false)] }
        arguments += extra.objects.map { $0.path(percentEncoded: false) }
        arguments += Self.codeSettings + Self.scriptSettings
        arguments += ["-o", output.path(percentEncoded: false)]
        return arguments
      })
  }

  /// This program build's stamp as a short name, for cache folders.
  static func hashStamp() -> String { hash(buildStamp) }

  /// The `swiftc` call that compiles an App's script module (its source
  /// file appended) to one object file and its module, for WebAssembly,
  /// against the prebuilt modules and the folders of the modules it builds
  /// on; nil without them or the SDK.
  func moduleBuild(name: String, folder: URL, object: URL, dependencies: [URL]) throws -> (executable: URL, arguments: [String])? {
    let products = buildDirectory.appending(path: Self.productsFolder, directoryHint: .isDirectory)
    guard FileManager.default.fileExists(atPath: products.appending(path: "Modules/HarmonyHSR.swiftmodule").path(percentEncoded: false))
        || FileManager.default.fileExists(atPath: products.appending(path: "HarmonyHSR.swiftmodule").path(percentEncoded: false)),
      let sdk = Self.wasmSDKRoot(),
      let swiftc = swiftExecutable?.deletingLastPathComponent().appending(path: "swiftc"),
      FileManager.default.isExecutableFile(atPath: swiftc.path(percentEncoded: false))
    else { return nil }
    let wasi = sdk.appending(path: "WASI.sdk").path(percentEncoded: false)
    let resources = sdk.appending(path: "swift.xctoolchain/usr/lib/swift_static").path(percentEncoded: false)
    return (
      swiftc,
      [
        "-target", "wasm32-unknown-wasip1", "-sdk", wasi, "-sysroot", wasi, "-resource-dir", resources,
        "-I", products.path(percentEncoded: false), "-I", products.appending(path: "Modules").path(percentEncoded: false),
      ] + dependencies.flatMap { ["-I", $0.path(percentEncoded: false)] } + [
        "-module-name", name, "-parse-as-library", "-swift-version", "6", "-no-color-diagnostics",
        "-Xcc", "-D_WASI_EMULATED_SIGNAL", "-Xcc", "-D_WASI_EMULATED_MMAN",
        "-emit-module", "-emit-module-path", folder.appending(path: "\(name).swiftmodule").path(percentEncoded: false),
        "-wmo", "-c", "-o", object.path(percentEncoded: false),
      ] + Self.codeSettings
    )
  }

  /// The WebAssembly Swift SDK's target folder, where SwiftPM installed it.
  private static func wasmSDKRoot() -> URL? {
    let home = URL(filePath: NSHomeDirectory(), directoryHint: .isDirectory)
    let bundles = [
      home.appending(path: "Library/org.swift.swiftpm/swift-sdks"),
      home.appending(path: ".swiftpm/swift-sdks"),
    ]
    return bundles.map {
      $0.appending(path: "\(wasmSDK).artifactbundle/\(wasmSDK)/wasm32-unknown-wasip1", directoryHint: .isDirectory)
    }.first { FileManager.default.fileExists(atPath: $0.appending(path: "WASI.sdk").path(percentEncoded: false)) }
  }

  /// Runs `executable` in the script package, its output in `log`.
  ///
  /// - Throws: ``HSRScriptCompilerError/buildFailed`` with the log's end on
  ///   a non-zero exit, ``HSRScriptCompilerError/timedOut``, cancellation.
  func run(_ executable: URL?, _ arguments: [String], timeoutSeconds: Int64, log logURL: URL) async throws {
    try Data().write(to: logURL)
    let log = try FileHandle(forWritingTo: logURL)
    let process = Process()
    process.executableURL = executable
    process.currentDirectoryURL = packageDirectory
    process.arguments = arguments
    process.standardOutput = log
    process.standardError = log
    do { try process.run() }
    catch { throw Self.close(log, after: HSRScriptCompilerError.couldNotStart(error.localizedDescription)) }

    let deadline = ContinuousClock().now + .seconds(timeoutSeconds)
    do {
      while process.isRunning {
        try Task.checkCancellation()
        guard ContinuousClock().now < deadline else {
          process.terminate()
          process.waitUntilExit()
          throw HSRScriptCompilerError.timedOut
        }
        try await Task.sleep(for: .milliseconds(20))
      }
    } catch {
      if process.isRunning { process.terminate(); process.waitUntilExit() }
      throw Self.close(log, after: error)
    }
    try log.close()
    guard process.terminationStatus == 0 else {
      throw HSRScriptCompilerError.buildFailed(process.terminationStatus, try Self.tail(of: logURL))
    }
  }

  /// Closes the compiler log on a path that is already failing with
  /// `failure`, and answers the error to throw.
  private static func close(_ log: FileHandle, after failure: any Error) -> any Error {
    HSRCleanup.error(after: failure, doing: "closing the compiler log") { try log.close() }
  }

  /// The first line of every `HarmonyHSR` file that is part of the script
  /// SDK, the module every script imports.
  public static let scriptSDKMarker = "// HSR script SDK"

  /// The `HarmonyHSR` files, relative to `sourceRoot`, whose first line is
  /// ``scriptSDKMarker``.
  static func scriptSDKFiles(in sourceRoot: URL) throws -> [String] {
    let names = try FileManager.default.contentsOfDirectory(atPath: sourceRoot.path(percentEncoded: false))
      .filter { $0.hasSuffix(".swift") }.sorted()
    return try names.filter { name in
      let handle = try FileHandle(forReadingFrom: sourceRoot.appending(path: name))
      defer {
        do { try handle.close() } catch {
          FileHandle.standardError.write(Data("HSR: closing \(name) failed: \(error)\n".utf8))
        }
      }
      let head = try handle.read(upToCount: scriptSDKMarker.utf8.count) ?? Data()
      return String(decoding: head, as: UTF8.self) == scriptSDKMarker
    }
  }

  /// The Swift files of the module folder `root`, sorted.
  static func swiftFiles(in root: URL) throws -> [String] {
    try FileManager.default.contentsOfDirectory(atPath: root.path(percentEncoded: false))
      .filter { $0.hasSuffix(".swift") }.sorted()
  }

  /// Writes the script package's SDK sources and manifest where they
  /// differ; answers whether anything changed (the prebuilt modules are then
  /// stale).
  @discardableResult
  private func preparePackage() throws -> Bool {
    var changed = false
    let sources = packageDirectory.appending(path: "Sources")
    let executable = sources.appending(path: "HarmonyScript")
    try FileManager.default.createDirectory(at: executable, withIntermediateDirectories: true)
    let sourceRoot = Self.packageRoot.appending(path: "Sources/HarmonyHSR")
    // The base SDK is one module, every file of `HarmonyHSR` that says it
    // belongs to it (``scriptSDKMarker``), so a new script-facing file is
    // never left out. Apps' modules are written from their interfaces.
    let supportRoot = Self.packageRoot.appending(path: "ScriptSupport")
    // Kten, the encoding of HSR's calls (``HSRWire``), from the same
    // package the HSR package depends on.
    let ktenRoot = Self.packageRoot.appending(path: "../../../../swift-packages/kten/Sources/Kten").standardizedFileURL
    let modules: [(name: String, root: URL, files: [String])] = [
      ("HarmonyHSR", sourceRoot, try Self.scriptSDKFiles(in: sourceRoot)),
      ("Kten", ktenRoot, try Self.swiftFiles(in: ktenRoot)),
      // ICU's data, empty: scripts keep Foundation without 34 MB of locales.
      ("HSRICUData", supportRoot.appending(path: "HSRICUData"), ["HSRICUData.c", "include/HSRICUData.h"]),
    ]
    // A file the SDK or Kten no longer has must not stay in the package.
    for module in modules where module.name != "HSRICUData" {
      let folder = sources.appending(path: module.name, directoryHint: .isDirectory)
      guard FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)) else { continue }
      let wanted = Set(module.files)
      for name in try FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false)) where !wanted.contains(name) {
        try FileManager.default.removeItem(at: folder.appending(path: name))
        changed = true
      }
    }
    // Only these modules are the package's: plugin modules earlier builds
    // copied from Harmony's own sources go.
    let targets: Set<String> = ["HarmonyHSR", "Kten", "HSRICUData", "HarmonyScript"]
    for name in try FileManager.default.contentsOfDirectory(atPath: sources.path(percentEncoded: false))
    where !targets.contains(name) {
      try FileManager.default.removeItem(at: sources.appending(path: name))
      changed = true
    }
    for module in modules {
      let directory = sources.appending(path: module.name)
      for name in module.files {
        let bytes = try Data(contentsOf: module.root.appending(path: name))
        let destination = directory.appending(path: name)
        try FileManager.default.createDirectory(
          at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: destination.path(percentEncoded: false)),
          try Data(contentsOf: destination) == bytes
        {
          continue
        }
        try bytes.write(to: destination, options: .atomic)
        changed = true
      }
    }

    // The HSR base plugin is always available to a script
    // (docs/PLUGIN_ARCHITECTURE.md): the script imports it, and Foundation
    // (`range(of:)`, `components(separatedBy:)`, dates), implicitly, so a
    // script needs no import line and its errors keep the model's line numbers.
    // The settings line makes a change of build settings a manifest change,
    // so the prebuilt modules are rebuilt with them.
    let manifest = """
      // swift-tools-version: 6.4
      // HSR script package, built with: \(Self.baseConfiguration) \(Self.baseSettings.joined(separator: " ")); scripts with \((Self.codeSettings + Self.scriptSettings).joined(separator: " ")) --strip-all
      import PackageDescription
      let package = Package(
        name: "HarmonyScript",
        targets: [
          .target(name: "Kten"),
          .target(name: "HarmonyHSR", dependencies: ["Kten"], swiftSettings: [.enableExperimentalFeature("Extern")]),
          .target(name: "HSRICUData"),
          .executableTarget(
            name: "HarmonyScript", dependencies: ["HarmonyHSR", "HSRICUData"],
            swiftSettings: [
              .enableExperimentalFeature("Extern"),
              .unsafeFlags(["-Xfrontend", "-import-module", "-Xfrontend", "HarmonyHSR", "-Xfrontend", "-import-module", "-Xfrontend", "Foundation"\((Self.codeSettings + Self.scriptSettings).map { ", \"\($0)\"" }.joined())]),
            ]),
        ],
        swiftLanguageModes: [.v6]
      )
      """
    let manifestURL = packageDirectory.appending(path: "Package.swift")
    let current =
      FileManager.default.fileExists(atPath: manifestURL.path(percentEncoded: false))
      ? try String(contentsOf: manifestURL, encoding: .utf8) : nil
    if current != manifest {
      try manifest.write(to: manifestURL, atomically: true, encoding: .utf8)
      changed = true
    }
    return changed
  }

  /// Runs `body` while nothing else builds in the script package: no other
  /// script of this compiler, and no other compiler on this computer.
  private func withPackage<Result>(timeoutSeconds: Int64, _ body: () async throws -> Result) async throws -> Result {
    await acquireBuildSlot()
    defer { releaseBuildSlot() }
    let lock = try await HSRScriptPackageLock(folder: packageDirectory, timeoutSeconds: timeoutSeconds)
    let result: Result
    do {
      result = try await body()
    } catch {
      throw HSRCleanup.error(after: error, doing: "releasing the script package") { try lock.release() }
    }
    try lock.release()
    return result
  }

  private func acquireBuildSlot() async {
    if building {
      await withCheckedContinuation { waiters.append($0) }
    } else {
      building = true
    }
  }

  private func releaseBuildSlot() {
    if waiters.isEmpty { building = false }
    else { waiters.removeFirst().resume() }
  }

  private static var packageRoot: URL {
    URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent()
      .deletingLastPathComponent()
      .deletingLastPathComponent()
  }

  /// Where HSR keeps what it builds on this computer: the script package,
  /// its modules and Wasmtime's builds (PLUGIN_ARCHITECTURE.md, Engine).
  static func cacheDirectory() -> URL? {
    #if os(Linux)
      let cacheHome = ProcessInfo.processInfo.environment["XDG_CACHE_HOME"]
        ?? URL(filePath: NSHomeDirectory()).appending(path: ".cache", directoryHint: .isDirectory).path
      return URL(filePath: cacheHome).appending(path: "Harmony/HSR", directoryHint: .isDirectory)
    #else
    FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
      .appending(path: "Harmony/HSR")
    #endif
  }

  /// The `swift` of the toolchain scripts compile with, ``swiftVersion``:
  /// as configured (`HARMONY_SWIFT_EXECUTABLE`), else swiftly's toolchain of
  /// that version, else swift.org's toolchain installed beside Xcode when it
  /// is that version, else the login `PATH`'s `swift` when it is that version
  /// (HSRSwiftToolchains, the resolution Swift Tools uses); nil when none is.
  private static func findSwift() throws -> URL? {
    if let configured = ProcessInfo.processInfo.environment["HARMONY_SWIFT_EXECUTABLE"] {
      let swift = URL(filePath: configured)
      if FileManager.default.isExecutableFile(atPath: swift.path(percentEncoded: false)) { return swift }
    }
    let toolchains = HSRSwiftToolchains(run: HSRHostProcess.run)
    if let installed = HSRSwiftToolchains.swiftly(swiftVersion, in: try toolchains.swiftlyToolchains()) {
      let swift = URL(filePath: installed.location).appending(path: "usr/bin/swift")
      if FileManager.default.isExecutableFile(atPath: swift.path(percentEncoded: false)) { return swift }
    }
    // swift.org's macOS installer puts its toolchain beside Xcode's, on no
    // PATH: the tunnel's launch agent, the installer's run of it and a
    // terminal all find it through xcrun alike.
    if let installed = try toolchains.swiftOrgSwift(), installed.version.contains("(swift-\(swiftVersion)-RELEASE)"),
      FileManager.default.isExecutableFile(atPath: installed.executable)
    {
      return URL(filePath: installed.executable)
    }
    guard try toolchains.isAvailable("swift"),
      try toolchains.version(of: nil).contains("(swift-\(swiftVersion)-RELEASE)")
    else { return nil }
    return URL(filePath: try toolchains.swiftExecutable(nil))
  }

  private static func findModule(in directory: URL) -> URL? {
    guard let enumerator = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: [.isRegularFileKey]) else { return nil }
    for case let url as URL in enumerator where url.lastPathComponent == "HarmonyScript.wasm" { return url }
    return nil
  }

  private static func tail(of file: URL) throws -> String {
    let bytes = try Data(contentsOf: file)
    let tail = bytes.suffix(32 * 1024)
    let prefix = bytes.count > tail.count ? "[Earlier compiler output omitted.]\n" : ""
    // Terminal color codes (ESC [ … m) are noise to the model reading this.
    let text = String(decoding: tail, as: UTF8.self)
      .replacing(#/\x1B\[[0-9;]*m/#, with: "")
    return prefix + text
  }
}

public enum HSRScriptCompilerError: Error, Equatable, Sendable, LocalizedError {
  case cacheUnavailable
  case swiftUnavailable
  case sourceTooLarge(Int)
  case couldNotStart(String)
  case timedOut
  case buildFailed(Int32, String)
  case moduleMissing
  case moduleTooLarge(Int)
  case swiftLookupFailed(String)
  case appModulesNeedSDK
  /// The system refused the script package's lock, with this `errno`.
  case packageNotLocked(Int32)

  public var errorDescription: String? {
    switch self {
    case .cacheUnavailable: "Harmony could not make a script build cache."
    case .swiftUnavailable:
      "Swift \(HSRScriptCompiler.swiftVersion) was not found. Install it with `swiftly install \(HSRScriptCompiler.swiftVersion)`, "
        + "and its WebAssembly SDK."
    case .sourceTooLarge(let size): "The Swift script is too large (\(size) bytes)."
    case .couldNotStart(let reason): "SwiftPM could not start: \(reason)"
    case .timedOut: "The Swift script build timed out."
    case .buildFailed(let status, let output): "Swift script build failed (status \(status)).\n\(output)"
    case .moduleMissing: "SwiftPM built successfully but did not produce a WebAssembly script."
    case .moduleTooLarge(let size): "The compiled Swift module is too large (\(size) bytes)."
    case .swiftLookupFailed(let reason): "Harmony could not look for the Swift toolchain: \(reason)"
    case .packageNotLocked(let code):
      "Harmony could not reserve its script build folder: \(String(cString: strerror(code))). "
        + "Check that its cache folder can be written, then run the script again."
    case .appModulesNeedSDK:
      "App modules need the swift-\(HSRScriptCompiler.swiftVersion)-RELEASE_wasm SDK and the prepared script package."
    }
  }
}
#endif

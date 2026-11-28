#if os(macOS) || os(Linux)
import Foundation

/// A prebuilt HSR plugin module or compiled script, compiled and ready to
/// run. The Swift bytes are compiled to WebAssembly when the plugin is
/// packaged, never when an operation loads it.
///
/// The module is compiled once, here, by ``HSRWasmEngine/preferred``
/// (PLUGIN_ARCHITECTURE.md, Engines): every run of it
/// (``runWASI(in:fuel:outputLimit:capabilities:)``,
/// ``invokeHSRPlugin(appID:operation:payload:hostCall:cancellation:)``,
/// ``invoke(_:arguments:)``) instantiates the compiled module afresh with its
/// own memory, fuel and imports, so keeping one value and running it again
/// skips the compile and shares no state between runs
/// (PLUGIN_ARCHITECTURE.md, Loading modules).
public struct HSRWasmModule: Sendable {
  /// The compiled module every run instantiates.
  private let compiled: any HSRCompiledWasmModule

  /// The engine the module runs in.
  public var engine: HSRWasmEngine { compiled.engine }

  /// Which engine and, in Wasmtime, which compiler built the module, for
  /// the log: `Wasmtime/Cranelift` or `WasmKit`.
  public var compiler: String {
    #if canImport(CWasmtime)
      if compiled is HSRWasmtimeModule { return "\(engine)/Cranelift" }
    #endif
    return "\(engine)"
  }

  /// The same module built faster, when a better build became available
  /// since this one was made (Wasmtime's Cranelift build, from the disk
  /// cache); nil when there is none. Keepers of compiled modules swap it in
  /// (PLUGIN_ARCHITECTURE.md, Engines).
  public func optimized() -> HSRWasmModule? {
    compiled.optimizedBuild().map(HSRWasmModule.init(compiled:))
  }

  /// Wraps a module an engine compiled.
  private init(compiled: any HSRCompiledWasmModule) {
    self.compiled = compiled
  }

  /// Checks a module's binary and readies it in the engine that runs it
  /// soonest (PLUGIN_ARCHITECTURE.md, Engines): Wasmtime when Cranelift's
  /// build of it is in the disk cache, otherwise WasmKit, with Cranelift's
  /// build queued in the background.
  ///
  /// - Throws: ``HSRWasmError/moduleTooLarge(_:)`` or
  ///   ``HSRWasmError/invalidModule`` before anything is read; the engine's
  ///   error for a malformed module.
  public init(bytes: Data) throws {
    try Self.check(bytes)
    compiled = try HSRWasmEngine.readied(bytes)
  }

  /// Checks a module's binary and compiles it in `engine` itself, now:
  /// Wasmtime compiles it with Cranelift on the calling thread when its
  /// build is not cached.
  public init(bytes: Data, engine: HSRWasmEngine) throws {
    try Self.check(bytes)
    compiled = try engine.compile(bytes)
  }

  /// Bounds a binary and checks its header before an engine reads it.
  private static func check(_ bytes: Data) throws {
    guard bytes.count <= maximumModuleBytes else { throw HSRWasmError.moduleTooLarge(bytes.count) }
    guard bytes.starts(with: [0x00, 0x61, 0x73, 0x6d]) else { throw HSRWasmError.invalidModule }
  }

  /// Invokes an exported function that accepts and returns only `i32` values.
  /// This small C ABI is the starting point for HSR's versioned host ABI.
  public func invoke(_ functionName: String, arguments: [UInt32] = []) throws -> UInt32 {
    let setup = HSRWasmInstanceSetup(
      arguments: ["harmony-plugin"], workFolder: nil, output: nil, fuel: engine.maximumFuel,
      memoryBytes: Self.maximumMemoryBytes, cancellation: HSRCancellationToken(), hostCall: nil)
    return try compiled.withInstance(setup) { instance in
      guard let result = try instance.call(functionName, arguments).first else {
        throw HSRWasmError.invalidResult(functionName)
      }
      return result
    }
  }

  /// Runs a prebuilt Swift/WASI module with only its selected Work folder
  /// preopened. No environment variables or host paths are inherited.
  public func runWASI(
    in workFolder: URL,
    fuel: UInt64 = Self.defaultFuel,
    outputLimit: Int = Self.maximumOutputBytes,
    capabilities suppliedRouter: HSRCapabilityRouter? = nil
  ) async throws -> String {
    // The whole folder is open to the script: it must not hold Harmony's
    // own secrets.
    if let secret = HSRPrivateFolders.contained(in: workFolder) {
      throw HSRWasmError.privateFolder(secret.path(percentEncoded: false))
    }
    // A budget meant for a faster engine is held to this one's cap.
    let fuel = min(fuel, engine.maximumFuel)
    let router = suppliedRouter ?? HSRCapabilityRouter(
      workFolder: workFolder,
      timeoutSeconds: max(1, Int64(fuel / engine.fuelPerSecond)))
    let captured = HSRWasmOutputCapture(pipe: Pipe(), limit: outputLimit, live: router.liveOutput)
    let readOutput = Task.detached(priority: .utility) { captured.readToEnd() }
    let knownPlugins = await HSRPluginModuleCache.shared.modules()
    let compiled = self.compiled
    let execution = Task.detached(priority: .userInitiated) {
      // App plugins this run calls stay compiled for its later calls and,
      // afterwards, for other runs (PLUGIN_ARCHITECTURE.md, Loading modules).
      let plugins = HSRPluginModuleSession(known: knownPlugins)
      let setup = HSRWasmInstanceSetup(
        arguments: ["harmony-script"], workFolder: workFolder, output: captured.writer, fuel: fuel,
        memoryBytes: Self.maximumMemoryBytes, cancellation: router.cancellation,
        hostCall: HSRWasmHostCall(
          answer: { router.respond(to: $0, plugins: plugins) }, cancellation: router.cancellation))
      let exitCode = try compiled.withInstance(setup) { try $0.start() }
      return (exitCode, plugins.loaded)
    }
    // The engine checks for a stop while the run computes, as long as this
    // keeps it interruptible.
    let result = await withTaskGroup(of: Void.self) { group in
      group.addTask { await compiled.keepInterruptible() }
      let result = await execution.result
      group.cancelAll()
      return result
    }
    switch result {
    case .failure(let error):
      let failure = await Self.finishCapture(captured, readOutput, after: error)
      if failure.error is HSRWasmError { throw failure.error }
      throw HSRWasmError.scriptCrashed(Self.crashReport(failure.error, output: failure.output))
    case .success(let (exitCode, loadedPlugins)):
      await HSRPluginModuleCache.shared.remember(loadedPlugins)
      try captured.closeWriter()
      let text = await readOutput.value
      guard exitCode == 0 else { throw HSRWasmError.scriptFailed(exitCode, text) }
      return text
    }
  }

  /// Ends the output capture of a run that failed with `failure`: closes the
  /// pipe so the reader sees the end, waits for it, and answers the error to
  /// throw with everything the script printed before it stopped.
  private static func finishCapture(
    _ captured: HSRWasmOutputCapture, _ reader: Task<String, Never>, after failure: any Error
  ) async -> (error: any Error, output: String) {
    let error = HSRCleanup.error(after: failure, doing: "closing the script's output pipe") {
      try captured.closeWriter()
    }
    return (error, await reader.value)
  }

  /// What a run that ended without an exit status says: everything the
  /// script printed, then the error that stopped it (a trap, such as an
  /// uncaught Swift error's `unreachable`).
  private static func crashReport(_ error: any Error, output: String) -> String {
    var report = output
    if !report.isEmpty, !report.hasSuffix("\n") { report += "\n" }
    report += "The script stopped: \(error)"
    return report
  }

  /// Bounds plugin binaries before parsing untrusted bytes.
  public static let maximumModuleBytes = 64 * 1024 * 1024
  public static let maximumMemoryBytes = 256 * 1024 * 1024
  public static let maximumOutputBytes = 2 * 1024 * 1024
  /// The most elements a module's table may grow to.
  static let maximumTableElements = 65_536
  /// About how many seconds of computing the largest fuel budget buys, in
  /// whichever engine runs it.
  public static let maximumComputeSeconds: UInt64 = 50
  /// Instruction budget granted per second of the model-requested timeout,
  /// in ``HSRWasmEngine/preferred``. A Swift script's runtime and
  /// Foundation start-up alone spend tens of millions.
  public static var fuelPerSecond: UInt64 { HSRWasmEngine.preferred.fuelPerSecond }
  /// The most a script may spend, whatever its timeout: about
  /// ``maximumComputeSeconds`` of computing. The timeout and cancellation
  /// still end it sooner by the clock.
  public static var defaultFuel: UInt64 { HSRWasmEngine.preferred.maximumFuel }
  /// The instruction budget of one App plugin or Helper call. An App module
  /// is a full Swift program (runtime and Foundation start-up, JSON); the
  /// call is still bounded by the script's time limit and its cancellation.
  public static var appPluginFuel: UInt64 { HSRWasmEngine.preferred.maximumFuel }

  /// Invokes one prebuilt App HSR plugin or Helper through ABI version 1.
  ///
  /// `hostCall` answers the module's own `hsr.call` requests. It runs on the
  /// calling thread, inside this call, so it need not be `Sendable`.
  public func invokeHSRPlugin(
    appID: String, operation: String, payload: Data,
    hostCall: @escaping (Data) -> Data,
    cancellation: HSRCancellationToken = HSRCancellationToken()
  ) throws -> Data {
    guard payload.count <= 256 * 1024 else { throw HSRWasmError.requestTooLarge(payload.count) }
    let setup = HSRWasmInstanceSetup(
      arguments: ["harmony-app-plugin"], workFolder: nil, output: nil, fuel: engine.maximumFuel,
      memoryBytes: Self.maximumMemoryBytes, cancellation: cancellation,
      hostCall: HSRWasmHostCall(answer: hostCall, cancellation: cancellation))
    return try compiled.withInstance(setup) { instance in
      let exitCode = try instance.start()
      guard exitCode == 0 else { throw HSRWasmError.scriptFailed(exitCode, "App plugin startup failed.") }
      guard instance.exportsFunction("hsr_alloc"), instance.exportsFunction("hsr_free"),
        instance.exportsFunction("hsr_receive"), let memory = instance.memory
      else { throw HSRWasmError.invalidAppPluginABI }

      let request = try JSONEncoder().encode(HSRAppPluginRequest(appID: appID, operation: operation, payload: payload))
      let requestPointer = try Self.allocatedMemory(in: instance, count: request.count)
      let responsePointer = try Self.allocatedMemory(in: instance, count: Self.maximumPluginResponseBytes)
      try Self.copy(request, into: memory, at: requestPointer)
      let values = try instance.call("hsr_receive", [
        requestPointer, UInt32(request.count), responsePointer, UInt32(Self.maximumPluginResponseBytes),
      ])
      /// Frees the plugin's memory on a path that fails with the ABI error.
      func invalidABI() -> any Error {
        HSRCleanup.error(after: HSRWasmError.invalidAppPluginABI, doing: "releasing the plugin's memory") {
          _ = try instance.call("hsr_free", [requestPointer])
          _ = try instance.call("hsr_free", [responsePointer])
        }
      }
      guard let responseCount = values.first else { throw invalidABI() }
      let count = Int(Int32(bitPattern: responseCount))
      // The memory the response was written to, read again: the call may
      // have grown it.
      guard count >= 0, count <= Self.maximumPluginResponseBytes, let memory = instance.memory,
        UInt64(responsePointer) + UInt64(count) <= UInt64(memory.byteCount)
      else { throw invalidABI() }
      let result = memory.read(offset: responsePointer, count: count)
      _ = try instance.call("hsr_free", [requestPointer])
      _ = try instance.call("hsr_free", [responsePointer])
      return result
    }
  }

  private static let maximumPluginResponseBytes = 1024 * 1024

  private static func allocatedMemory(in instance: any HSRWasmInstance, count: Int) throws -> UInt32 {
    guard let pointer = try instance.call("hsr_alloc", [UInt32(count)]).first, pointer != 0, pointer != UInt32.max
    else { throw HSRWasmError.invalidAppPluginABI }
    return pointer
  }

  private static func copy(_ data: Data, into memory: any HSRWasmGuestMemory, at pointer: UInt32) throws {
    guard UInt64(pointer) + UInt64(data.count) <= UInt64(memory.byteCount) else {
      throw HSRWasmError.invalidAppPluginABI
    }
    memory.write(data, at: pointer)
  }

  /// The answer an `hsr.call` gets in place of one too big for its buffer:
  /// an HSR error naming the size and the limit, so the script can ask for
  /// less instead of failing with a bare code.
  static func oversizedAnswer(size: Int, capacity: Int) -> Data {
    let message =
      "The answer is \(size) bytes, over the \(capacity) bytes one HSR call can return. "
      + "Ask for less at once: a narrower folder, fewer files, or a page of the results."
    return Data("{\"error\":\"\(message)\"}".utf8)
  }
}
#endif

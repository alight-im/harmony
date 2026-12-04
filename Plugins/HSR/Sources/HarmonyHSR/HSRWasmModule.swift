#if os(macOS) || os(Linux)
import Foundation

/// A prebuilt HSR plugin module or compiled script, compiled to machine code
/// and ready to run. The Swift bytes are compiled to WebAssembly when the
/// plugin is packaged, never when an operation loads it.
///
/// Wasmtime compiles the module once, here (PLUGIN_ARCHITECTURE.md, Engine):
/// every run of it (``runWASI(in:fuel:outputLimit:capabilities:)``,
/// ``invokeHSRPlugin(appID:operation:payload:hostCall:cancellation:)``,
/// ``invoke(_:arguments:)``) instantiates the compiled module afresh with its
/// own memory, fuel and imports, so keeping one value and running it again
/// skips the compile and shares no state between runs
/// (PLUGIN_ARCHITECTURE.md, Loading modules).
public struct HSRWasmModule: Sendable {
  /// The compiled module every run instantiates.
  private let compiled: HSRWasmtimeModule

  /// Which compiler built the module, for the log: `Wasmtime/Winch` or
  /// `Wasmtime/Cranelift`.
  public var compiler: String { "Wasmtime/\(compiled.tier)" }

  /// The same module built by Cranelift, once its build is in the disk
  /// cache, for a module Winch built; nil otherwise. Keepers of compiled
  /// modules swap it in (PLUGIN_ARCHITECTURE.md, Engine).
  public func optimized() -> HSRWasmModule? {
    compiled.optimizedBuild().map(HSRWasmModule.init(compiled:))
  }

  /// Wraps a module Wasmtime compiled.
  private init(compiled: HSRWasmtimeModule) {
    self.compiled = compiled
  }

  /// Checks a module's binary and compiles it: Cranelift's build from the
  /// disk cache when it is there, otherwise Winch's, now, with Cranelift's
  /// queued in the background (PLUGIN_ARCHITECTURE.md, Engine).
  ///
  /// - Throws: ``HSRWasmError/moduleTooLarge(_:)`` or
  ///   ``HSRWasmError/invalidModule`` before anything is read; Wasmtime's
  ///   error for a malformed module.
  public init(bytes: Data) throws {
    try Self.check(bytes)
    compiled = try HSRWasmtimeEngine.shared.module(bytes)
  }

  /// Bounds a binary and checks its header before Wasmtime reads it.
  private static func check(_ bytes: Data) throws {
    guard bytes.count <= maximumModuleBytes else { throw HSRWasmError.moduleTooLarge(bytes.count) }
    guard bytes.starts(with: [0x00, 0x61, 0x73, 0x6d]) else { throw HSRWasmError.invalidModule }
  }

  /// Invokes an exported function that accepts and returns only `i32` values.
  /// This small C ABI is the starting point for HSR's versioned host ABI.
  public func invoke(_ functionName: String, arguments: [UInt32] = []) throws -> UInt32 {
    let setup = HSRWasmInstanceSetup(
      arguments: ["harmony-plugin"], workFolder: nil, output: nil, fuel: Self.defaultFuel,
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
    let fuel = min(fuel, Self.defaultFuel)
    let router = suppliedRouter ?? HSRCapabilityRouter(
      workFolder: workFolder,
      timeoutSeconds: max(1, Int64(fuel / Self.fuelPerSecond)))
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
    // Wasmtime checks for a stop while the run computes, as long as this
    // keeps advancing its epoch.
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
  /// script printed (a Swift fatal error's message among it), then why it
  /// stopped, such as "its own code hit a Swift runtime error" for the
  /// `unreachable` Swift's runtime ends a failed precondition with.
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
  /// About how many seconds of computing the largest fuel budget buys.
  public static let maximumComputeSeconds: UInt64 = 50
  /// Instruction budget granted per second of the model-requested timeout:
  /// about what Wasmtime's code runs in a second on an M1. A Swift script's
  /// runtime and Foundation start-up alone spend tens of millions.
  public static let fuelPerSecond: UInt64 = 2_500_000_000
  /// The most a script may spend, whatever its timeout: about
  /// ``maximumComputeSeconds`` of computing. The timeout and cancellation
  /// still end it sooner by the clock.
  public static let defaultFuel: UInt64 = fuelPerSecond * maximumComputeSeconds
  /// The instruction budget of one App plugin or Helper call. An App module
  /// is a full Swift program (runtime and Foundation start-up, Kten); the
  /// call is still bounded by the script's time limit and its cancellation.
  public static let appPluginFuel: UInt64 = defaultFuel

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
      arguments: ["harmony-app-plugin"], workFolder: nil, output: nil, fuel: Self.appPluginFuel,
      memoryBytes: Self.maximumMemoryBytes, cancellation: cancellation,
      hostCall: HSRWasmHostCall(answer: hostCall, cancellation: cancellation))
    return try compiled.withInstance(setup) { instance in
      let exitCode = try instance.start()
      guard exitCode == 0 else { throw HSRWasmError.scriptFailed(exitCode, "App plugin startup failed.") }
      guard instance.exportsFunction("hsr_alloc"), instance.exportsFunction("hsr_free"),
        instance.exportsFunction("hsr_receive"), let memory = instance.memory
      else { throw HSRWasmError.invalidAppPluginABI }

      let request = try HSRWire.encode(HSRAppPluginRequest(appID: appID, operation: operation, payload: payload))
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

  private static func allocatedMemory(in instance: HSRWasmtimeInstance, count: Int) throws -> UInt32 {
    guard let pointer = try instance.call("hsr_alloc", [UInt32(count)]).first, pointer != 0, pointer != UInt32.max
    else { throw HSRWasmError.invalidAppPluginABI }
    return pointer
  }

  private static func copy(_ data: Data, into memory: HSRWasmtimeMemory, at pointer: UInt32) throws {
    guard UInt64(pointer) + UInt64(data.count) <= UInt64(memory.byteCount) else {
      throw HSRWasmError.invalidAppPluginABI
    }
    memory.write(data, at: pointer)
  }

  /// The answer an `hsr.call` gets in place of one too big for its buffer:
  /// an HSR error naming the size, so a module can ask for less instead of
  /// failing with a bare code. With `pending` the host kept the answer, and
  /// the error carries its size for the module to collect it
  /// (``HSRHostResponse/pending``).
  ///
  /// - Throws: The encoder's error.
  static func oversizedAnswer(size: Int, capacity: Int, pending: Bool) throws -> Data {
    guard pending else {
      let message =
        "The answer is \(size) bytes, over the \(HSRWasmHostCall.maximumPendingBytes) bytes one HSR call can "
        + "return. Ask for less at once: a narrower folder, fewer files, or a page of the results."
      return try HSRWire.encode(HSRHostResponse(payload: nil, error: message))
    }
    let message =
      "The answer is \(size) bytes, over the \(capacity) bytes this module's buffer holds; "
      + "the host kept it to be collected."
    return try HSRWire.encode(HSRHostResponse(payload: nil, error: message, pending: size))
  }
}
#endif

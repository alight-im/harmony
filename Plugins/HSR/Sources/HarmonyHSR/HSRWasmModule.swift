#if os(macOS) || os(Linux)
import Foundation
@_spi(Fuzzing) import WasmKit
import WasmKitWASI

/// A prebuilt HSR plugin module or compiled script, parsed and ready to run.
/// The bytes are compiled when the plugin is packaged, never when an
/// operation loads it.
///
/// The module is parsed once, here: every run of it (``runWASI(in:fuel:outputLimit:capabilities:)``,
/// ``invokeHSRPlugin(appID:operation:payload:hostCall:cancellation:)``,
/// ``invoke(_:arguments:)``) instantiates the parsed module in a fresh store
/// with its own memory, fuel and imports, so keeping one value and running it
/// again skips the parse — up to a second for a script's 27 MB module —
/// and shares no state between runs (PLUGIN_ARCHITECTURE.md, Loading modules).
public struct HSRWasmModule: Sendable {
  /// The parsed module every run instantiates.
  private let module: Module

  /// Checks and parses a module's binary.
  ///
  /// - Throws: ``HSRWasmError/moduleTooLarge(_:)`` or
  ///   ``HSRWasmError/invalidModule`` before anything is parsed; WasmKit's
  ///   parse error for a malformed module.
  public init(bytes: Data) throws {
    guard bytes.count <= Self.maximumModuleBytes else { throw HSRWasmError.moduleTooLarge(bytes.count) }
    guard bytes.starts(with: [0x00, 0x61, 0x73, 0x6d]) else { throw HSRWasmError.invalidModule }
    module = try parseWasm(bytes: Array(bytes))
  }

  /// Invokes an exported function that accepts and returns only `i32` values.
  /// This small C ABI is the starting point for HSR's versioned host ABI.
  public func invoke(_ functionName: String, arguments: [UInt32] = []) throws -> UInt32 {
    let engine = Engine(configuration: EngineConfiguration(fuelMetering: true))
    let store = Store(engine: engine)
    store.fuel = Fuel(remaining: Self.defaultFuel)
    store.resourceLimiter = HSRResourceLimiter(memoryBytes: Self.maximumMemoryBytes)
    let instance = try module.instantiate(store: store, imports: Imports())
    guard let function = instance.exports[function: functionName] else {
      throw HSRWasmError.missingExport(functionName)
    }
    let values = try function(arguments.map { Value.i32($0) })
    guard case .i32(let result)? = values.first else { throw HSRWasmError.invalidResult(functionName) }
    return result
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
    let input = Pipe()
    let output = Pipe()
    let router = suppliedRouter ?? HSRCapabilityRouter(
      workFolder: workFolder,
      timeoutSeconds: max(1, Int64(fuel / Self.fuelPerSecond)))
    try input.fileHandleForWriting.close()
    let captured = PipeOutput(pipe: output, limit: outputLimit, live: router.liveOutput)
    let readOutput = Task.detached(priority: .utility) { captured.readToEnd() }
    let knownPlugins = await HSRPluginModuleCache.shared.modules()
    let module = self.module
    let execution = Task.detached(priority: .userInitiated) {
      // App plugins this run calls stay parsed for its later calls and,
      // afterwards, for other runs (PLUGIN_ARCHITECTURE.md, Loading modules).
      let plugins = HSRPluginModuleSession(known: knownPlugins)
      let engine = Engine(configuration: EngineConfiguration(fuelMetering: true))
      let store = Store(engine: engine)
      store.fuel = Fuel(remaining: fuel)
      store.resourceLimiter = HSRResourceLimiter(memoryBytes: Self.maximumMemoryBytes)
      let wasi = try WASIBridgeToHost(
        args: ["harmony-script"], environment: [:],
        preopens: [.init(guestPath: "/work", hostPath: workFolder.standardizedFileURL.path(percentEncoded: false))],
        stdin: input.fileHandleForReading.fileDescriptor,
        stdout: output.fileHandleForWriting.fileDescriptor,
        stderr: output.fileHandleForWriting.fileDescriptor)
      let exitCode = try wasi.runAndClose { wasi in
        var imports = Imports()
        wasi.link(to: &imports, store: store)
        imports.define(
          module: "hsr", name: "call",
          Self.hostFunction(
            store: store, call: { router.respond(to: $0, plugins: plugins) },
            cancellation: router.cancellation))
        let instance = try module.instantiate(store: store, imports: imports)
        return try wasi.start(instance)
      }
      return (exitCode, plugins.loaded)
    }
    switch await execution.result {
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
    _ captured: PipeOutput, _ reader: Task<String, Never>, after failure: any Error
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
  /// Instruction budget granted per second of the model-requested timeout.
  /// About what WasmKit runs in a second; a Swift script's runtime and
  /// Foundation start-up alone spend tens of millions.
  public static let fuelPerSecond: UInt64 = 200_000_000
  /// The most a script may spend, whatever its timeout; the timeout and
  /// cancellation still end it sooner by the clock.
  public static let defaultFuel: UInt64 = 10_000_000_000
  /// The instruction budget of one App plugin or Helper call. An App module
  /// is a full Swift program (runtime and Foundation start-up, JSON) and
  /// spent the script's whole budget on that alone; the call is still
  /// bounded by the script's time limit and its cancellation.
  public static let appPluginFuel: UInt64 = 10_000_000_000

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
    let engine = Engine(configuration: EngineConfiguration(fuelMetering: true))
    let store = Store(engine: engine)
    store.fuel = Fuel(remaining: Self.appPluginFuel)
    store.resourceLimiter = HSRResourceLimiter(memoryBytes: Self.maximumMemoryBytes)
    let input = Pipe()
    try input.fileHandleForWriting.close()
    let null = FileHandle.nullDevice.fileDescriptor
    let wasi = try WASIBridgeToHost(
      args: ["harmony-app-plugin"], environment: [:], preopens: [],
      stdin: input.fileHandleForReading.fileDescriptor, stdout: null, stderr: null)
    return try wasi.runAndClose { wasi in
      var imports = Imports()
      wasi.link(to: &imports, store: store)
      imports.define(
        module: "hsr", name: "call",
        Self.hostFunction(store: store, call: hostCall, cancellation: cancellation))
      let instance = try module.instantiate(store: store, imports: imports)
      let exitCode = try wasi.start(instance)
      guard exitCode == 0 else { throw HSRWasmError.scriptFailed(exitCode, "App plugin startup failed.") }
      guard let allocate = instance.exports[function: "hsr_alloc"],
            let release = instance.exports[function: "hsr_free"],
            let receive = instance.exports[function: "hsr_receive"],
            let memory = instance.exports[memory: "memory"]
      else { throw HSRWasmError.invalidAppPluginABI }

      let request = try JSONEncoder().encode(HSRAppPluginRequest(appID: appID, operation: operation, payload: payload))
      let requestPointer = try Self.allocatedMemory(allocate, count: request.count)
      let responsePointer = try Self.allocatedMemory(allocate, count: Self.maximumPluginResponseBytes)
      try Self.copy(request, into: memory, at: requestPointer)
      let values = try receive([
        .i32(requestPointer), .i32(UInt32(request.count)),
        .i32(responsePointer), .i32(UInt32(Self.maximumPluginResponseBytes)),
      ])
      /// Frees the plugin's memory on a path that fails with the ABI error.
      func invalidABI() -> any Error {
        HSRCleanup.error(after: HSRWasmError.invalidAppPluginABI, doing: "releasing the plugin's memory") {
          _ = try release([.i32(requestPointer)])
          _ = try release([.i32(responsePointer)])
        }
      }
      guard case .i32(let responseCount)? = values.first else { throw invalidABI() }
      let count = Int(Int32(bitPattern: responseCount))
      guard count >= 0, count <= Self.maximumPluginResponseBytes else { throw invalidABI() }
      let result = memory.withUnsafeBufferPointer(offset: UInt(responsePointer), count: count) { Data($0) }
      _ = try release([.i32(requestPointer)])
      _ = try release([.i32(responsePointer)])
      return result
    }
  }

  private static let maximumPluginResponseBytes = 1024 * 1024

  private static func allocatedMemory(_ allocate: Function, count: Int) throws -> UInt32 {
    let values = try allocate([.i32(UInt32(count))])
    guard case .i32(let pointer)? = values.first, pointer != 0, pointer != UInt32.max else {
      throw HSRWasmError.invalidAppPluginABI
    }
    return pointer
  }

  private static func copy(_ data: Data, into memory: Memory, at pointer: UInt32) throws {
    guard UInt64(pointer) + UInt64(data.count) <= UInt64(memory.byteCount) else {
      throw HSRWasmError.invalidAppPluginABI
    }
    data.withUnsafeBytes { bytes in
      memory.withUnsafeMutableBufferPointer(offset: UInt(pointer), count: data.count) { destination in
        destination.copyMemory(from: bytes)
      }
    }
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

  private static func hostFunction(
    store: Store, call: @escaping (Data) -> Data,
    cancellation: HSRCancellationToken
  ) -> Function {
    Function(store: store, parameters: [.i32, .i32, .i32, .i32], results: [.i32]) { caller, arguments in
      guard !cancellation.isCancelled else { throw HSRWasmError.cancelled }
      guard arguments.count == 4,
            let memory = caller.instance?.exports[memory: "memory"]
      else { return [.i32(UInt32.max)] }
      let requestOffset = arguments[0].i32
      let requestLength = arguments[1].i32
      let responseOffset = arguments[2].i32
      let responseCapacity = arguments[3].i32
      guard requestLength <= 256 * 1024, responseCapacity <= 1024 * 1024,
            UInt64(requestOffset) + UInt64(requestLength) <= UInt64(memory.byteCount),
            UInt64(responseOffset) + UInt64(responseCapacity) <= UInt64(memory.byteCount)
      else { return [.i32(UInt32.max)] }
      let request = memory.withUnsafeBufferPointer(
        offset: UInt(requestOffset), count: Int(requestLength)) { Data($0) }
      var response = call(request)
      guard !cancellation.isCancelled else { throw HSRWasmError.cancelled }
      // An answer too big for the script's buffer comes back as an error
      // the script can read, saying why, instead of a bare failure code.
      if response.count > Int(responseCapacity) {
        response = oversizedAnswer(size: response.count, capacity: Int(responseCapacity))
        guard response.count <= Int(responseCapacity) else { return [.i32(UInt32.max)] }
      }
      response.withUnsafeBytes { bytes in
        memory.withUnsafeMutableBufferPointer(
          offset: UInt(responseOffset), count: response.count) { target in
            target.copyMemory(from: bytes)
          }
      }
      return [.i32(UInt32(response.count))]
    }
  }
}

/// A failure while loading or invoking a prebuilt HSR WebAssembly module.
public enum HSRWasmError: Error, Equatable, Sendable, LocalizedError {
  case invalidModule
  case moduleTooLarge(Int)
  case missingExport(String)
  case invalidResult(String)
  case requestTooLarge(Int)
  case invalidAppPluginABI
  case cancelled
  case scriptFailed(UInt32, String)
  /// The script's run ended without an exit status (a trap, such as an
  /// uncaught error's `unreachable`): everything it printed, then why.
  case scriptCrashed(String)
  /// The Work folder holds one of Harmony's private folders.
  case privateFolder(String)

  public var errorDescription: String? {
    switch self {
    case .privateFolder(let path):
      "This Work folder contains Harmony's private data (\(path)), which a script must never see. Choose a folder inside it instead."
    case .invalidModule: "The HSR plugin is not a WebAssembly module."
    case .moduleTooLarge(let size): "The HSR plugin module is too large (\(size) bytes)."
    case .missingExport(let name): "The HSR plugin does not export \(name)."
    case .invalidResult(let name): "The HSR plugin export \(name) must return one i32 value."
    case .requestTooLarge(let size): "The App plugin request is too large (\(size) bytes)."
    case .invalidAppPluginABI: "The App HSR plugin does not implement ABI version 1."
    case .cancelled: "The HSR operation was cancelled."
    case .scriptFailed(let code, let output): "The WebAssembly script exited with status \(code).\n\(output)"
    case .scriptCrashed(let report): report
    }
  }
}

private final class HSRResourceLimiter: ResourceLimiter, Sendable {
  let memoryBytes: Int

  init(memoryBytes: Int) { self.memoryBytes = memoryBytes }

  func limitMemoryGrowth(to desired: Int) throws -> Bool { desired <= memoryBytes }

  func limitTableGrowth(to desired: Int) throws -> Bool { desired <= 65_536 }
}

private final class PipeOutput: @unchecked Sendable {
  private let pipe: Pipe
  private let limit: Int
  /// Hears each chunk as the script prints it (docs/DATA.md, Background jobs).
  private let live: (@Sendable (Data) -> Void)?

  init(pipe: Pipe, limit: Int, live: (@Sendable (Data) -> Void)?) {
    self.pipe = pipe
    self.limit = max(0, limit)
    self.live = live
  }

  func readToEnd() -> String {
    var bytes = Data()
    var didTruncate = false
    while true {
      let chunk = pipe.fileHandleForReading.readData(ofLength: 16 * 1024)
      guard !chunk.isEmpty else { break }
      live?(chunk)
      bytes.append(chunk)
      if bytes.count > limit {
        didTruncate = true
        bytes = Data(bytes.suffix(limit))
      }
    }
    let text = String(decoding: bytes, as: UTF8.self)
    return didTruncate ? "[Earlier output omitted.]\n\(text)" : text
  }

  /// Closes the write end, which lets ``readToEnd()`` see the end of the output.
  func closeWriter() throws { try pipe.fileHandleForWriting.close() }
}
#endif

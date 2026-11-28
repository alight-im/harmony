import Foundation
import HarmonyClient
import HarmonyCore
import HarmonyHSR
import Logging

/// Runs one Work script on this computer and returns what the model reads back
/// (docs/DATA.md, Tunnel).
struct TunnelCallRunner: Sendable {
  /// The Work folder the call is allowed to access.
  let folder: URL
  /// Whether the call has a Work folder: a forwarded call may have none,
  /// and then has no files.
  let hasFolder: Bool
  let connection: HarmonyConnection
  /// This computer's machine id.
  let machine: String
  /// The conversation the call belongs to, whose Work folder a call this
  /// one forwards runs in on the other machine.
  let conversation: String?
  /// The call this runs, whose live output it streams.
  let call: String
  let logger: Logger

  init(
    folder path: String, connection: HarmonyConnection, machine: String, conversation: String, call: String,
    logger: Logger
  ) {
    self.call = call
    self.logger = logger
    hasFolder = !path.isEmpty
    folder = hasFolder
      ? URL(filePath: path).standardizedFileURL.resolvingSymlinksInPath()
      : FileManager.default.temporaryDirectory.appending(path: "harmony-no-work-folder", directoryHint: .isDirectory)
    self.connection = connection
    self.machine = machine
    self.conversation = conversation.isEmpty ? nil : conversation
  }

  /// Compiles and runs one Swift script. The host grants the WASM module only
  /// the selected Work folder.
  @concurrent func run(_ input: TunnelCallInput) async throws -> String {
    do {
      try Task.checkCancellation()
      guard let tool = TunnelTool(rawValue: input.tool) else {
        return "Unsupported tunnel tool: \(input.tool)."
      }
      switch tool {
      case .runScript:
        guard let script = input.script, !script.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
          return "Give a Swift script."
        }
        return try await run(script, patches: [], timeout: input.allowedSeconds)

      case .patchAndRunScript:
        guard let script = input.script, !script.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
          return "Give a Swift script."
        }
        let replacements = try (input.patches ?? []).map { patch -> HSRTextReplacement in
          let occurrences = patch.expectedOccurrences ?? 1
          guard let count = Int(exactly: occurrences) else {
            throw HSRRunnerError.invalidOccurrenceCount(patch.path, occurrences)
          }
          return HSRTextReplacement(
            path: patch.path, find: patch.find, replaceWith: patch.replace,
            expectedOccurrences: count)
        }
        return try await run(script, patches: replacements, timeout: input.allowedSeconds)

      case .applyPatchV4A:
        guard hasFolder else {
          throw HSRRunnerError.workFolderUnavailable(folder.path(percentEncoded: false))
        }
        guard let patch = input.patch, !patch.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
          return "Give a V4A patch."
        }
        return try HSRApplyPatchV4A.apply(patch, in: HSRFileSystem(root: folder))

      case .hostCall:
        guard let request = input.request else { throw HSRRunnerError.requestMissing }
        return try await serve(request, timeout: input.allowedSeconds)

      case .bash:
        guard let command = input.command, !command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
          return "Give a shell command."
        }
        guard TunnelBashCommand.isAvailable else { return TunnelBashCommand.unavailableResult }
        var isDirectory: ObjCBool = false
        guard hasFolder,
          FileManager.default.fileExists(atPath: folder.path(percentEncoded: false), isDirectory: &isDirectory),
          isDirectory.boolValue
        else { throw HSRRunnerError.workFolderUnavailable(folder.path(percentEncoded: false)) }
        return try await runCommand(command, timeout: input.allowedSeconds)

      }
    } catch is CancellationError {
      throw CancellationError()
    } catch {
      if Task.isCancelled || (error as? HSRWasmError) == .cancelled { throw CancellationError() }
      // An error that describes itself (a compiler's output, Harmony's own
      // errors) reads as its text; `localizedDescription` hides the others'
      // cases (WasmKit's reads "error 1"), so they read as themselves.
      if let described = error as? any LocalizedError, let text = described.errorDescription {
        return "Failed: \(text)"
      }
      return "Failed: \(error)"
    }
  }

  private func run(_ script: String, patches: [HSRTextReplacement], timeout: Int64) async throws -> String {
    var isDirectory: ObjCBool = false
    guard FileManager.default.fileExists(atPath: folder.path(percentEncoded: false), isDirectory: &isDirectory),
          isDirectory.boolValue
    else { throw HSRRunnerError.workFolderUnavailable(folder.path(percentEncoded: false)) }

    let files = HSRFileSystem(root: folder)
    // A script run before answers its module already parsed
    // (PLUGIN_ARCHITECTURE.md, Loading modules).
    let started = ContinuousClock.now
    let module = try await HSRScriptCompiler.shared.module(for: script, timeoutSeconds: timeout)
    let prepared = ContinuousClock.now
    try Task.checkCancellation()
    if !patches.isEmpty { _ = try StringReplaceBatch.apply(patches, in: files) }
    try Task.checkCancellation()
    // Fuel goes at the rate of the engine the module runs in.
    let fuel = min(UInt64(timeout) * module.engine.fuelPerSecond, module.engine.maximumFuel)
    let cancellation = HSRCancellationToken()
    let (events, sink) = AsyncStream.makeStream(of: LiveOutputEvent.self)
    let capabilities = router(timeout: timeout, cancellation: cancellation) { sink.yield(.chunk($0)) }
    return try await withTaskCancellationHandler {
      try await withThrowingTaskGroup(of: Void.self) { group in
        group.addTask { await streamLiveOutput(events) }
        group.addTask {
          while true {
            try await Task.sleep(for: Self.progressInterval)
            sink.yield(.tick)
          }
        }
        defer {
          sink.finish()
          group.cancelAll()
        }
        let result = try await module.runWASI(in: folder, fuel: fuel, capabilities: capabilities)
        // Where a script's time went: building or finding its module, then
        // instantiating and running it (PLUGIN_ARCHITECTURE.md, Script speed).
        logger.info(
          "script timing",
          metadata: [
            "call": "\(call)", "module": "\(prepared - started)", "run": "\(ContinuousClock.now - prepared)",
            "engine": "\(module.compiler)",
          ])
        return TunnelCallRecord.clipped(result)
      }
    } onCancel: {
      cancellation.cancel()
    }
  }

  /// How often the live output reaches the server, at most.
  static let progressInterval = Duration.seconds(1)

  /// What reaches the live output: a chunk printed, or the interval passing.
  enum LiveOutputEvent: Sendable {
    case chunk(Data)
    case tick
  }

  /// Gathers the live output and sends what is new once per interval
  /// (docs/DATA.md, Background jobs). A failed send is logged; the server
  /// keeps the last one that arrived, and the next one carries it all.
  func streamLiveOutput(_ events: AsyncStream<LiveOutputEvent>) async {
    var bytes = Data()
    var changed = false
    for await event in events {
      switch event {
      case .chunk(let chunk):
        bytes.append(chunk)
        // Four bytes a character at most: this keeps every character the
        // server keeps.
        let keep = TunnelCallRecord.liveOutputLimit * 4
        if bytes.count > keep { bytes = Data(bytes.suffix(keep)) }
        changed = true
      case .tick:
        guard changed else { continue }
        changed = false
        do {
          try await connection.progressTunnelCall(TunnelCallProgress(
            call: call, output: String(decoding: bytes, as: UTF8.self), at: TunnelAgent.now()))
        } catch is CancellationError {
          return
        } catch {
          logger.warning("live output not sent", metadata: ["call": "\(call)", "error": "\(error)"])
        }
      }
    }
  }

  /// Runs one HSR host request another machine or an App's UI forwarded
  /// here, as a script's call, and answers the HSR answer's bytes as base64
  /// (docs/DATA.md, Tunnel). It never forwards on: a request reaching here
  /// runs here.
  private func serve(_ request: Data, timeout: Int64) async throws -> String {
    if hasFolder {
      var isDirectory: ObjCBool = false
      guard FileManager.default.fileExists(atPath: folder.path(percentEncoded: false), isDirectory: &isDirectory),
        isDirectory.boolValue
      else { throw HSRRunnerError.workFolderUnavailable(folder.path(percentEncoded: false)) }
    } else {
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }
    let cancellation = HSRCancellationToken()
    let capabilities = router(timeout: timeout, cancellation: cancellation, forwards: false)
    return try await withTaskCancellationHandler {
      try await Self.respond(request, with: capabilities).base64EncodedString()
    } onCancel: {
      cancellation.cancel()
    }
  }

  /// Answers off the caller's executor: the router blocks while an App
  /// plugin or a forwarded call runs.
  @concurrent private static func respond(_ request: Data, with router: HSRCapabilityRouter) async throws -> Data {
    router.respond(to: request)
  }

  /// The HSR host for one call: App data through this connection, and
  /// calls `on:` another machine forwarded through it unless `forwards` is
  /// false.
  private func router(
    timeout: Int64, cancellation: HSRCancellationToken, forwards: Bool = true,
    liveOutput: (@Sendable (Data) -> Void)? = nil
  ) -> HSRCapabilityRouter {
    let conversation = conversation
    let bridge = HSRConnectionBridge(
      connection: connection, timeoutSeconds: timeout, cancellation: cancellation, conversation: conversation)
    var relay: (@Sendable (String, Data) throws -> Data)?
    if forwards {
      relay = { target, request in
        try bridge.relay(machine: target, request: request, conversation: conversation)
      }
    }
    return HSRCapabilityRouter(
      workFolder: folder, timeoutSeconds: timeout, appData: bridge.call, relay: relay,
      localMachine: machine, liveOutput: liveOutput, cancellation: cancellation)
  }
}

private enum HSRRunnerError: Error, Sendable, LocalizedError {
  case invalidOccurrenceCount(String, Int64)
  case workFolderUnavailable(String)
  case requestMissing

  var errorDescription: String? {
    switch self {
    case .requestMissing:
      "The forwarded call has no request."
    case .invalidOccurrenceCount(let path, let count):
      "The expected match count for \(path) is outside the supported range: \(count)."
    case .workFolderUnavailable(let path):
      "The selected Work folder is unavailable: \(path)."
    }
  }
}

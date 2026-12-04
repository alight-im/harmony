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
      // `patch_and_run_script` arrives as its already patched script: the
      // server applied the edits to the previous script (TunnelTools).
      case .runScript, .patchAndRunScript:
        guard let script = input.script, !script.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
          return "Give a Swift script."
        }
        return try await run(script, patches: [], timeout: input.allowedSeconds)

      // A monitor runs as a script whose printed lines also reach the
      // conversation as events (docs/DATA.md, Monitor scripts); the server
      // patched it already, as for `patch_and_run_script`.
      case .runMonitorScript, .patchAndRunMonitorScript:
        guard let script = input.script, !script.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
          return "Give a Swift script."
        }
        return try await run(script, patches: [], timeout: input.allowedSeconds, monitor: true)

      case .applyPatchV4A:
        // No model is offered the tool any more; scripts call ApplyPatchV4A.apply.
        return "apply_patch_v4a is gone: apply a V4A patch from a script with ApplyPatchV4A.apply(patch)."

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

      case .syncWorkspace:
        return try await syncWorkspace(timeout: input.allowedSeconds)
      }
    } catch is CancellationError {
      throw CancellationError()
    } catch {
      if Task.isCancelled || (error as? HSRWasmError) == .cancelled { throw CancellationError() }
      if input.tool == TunnelTool.syncWorkspace.rawValue { throw error }
      // An error that describes itself (a compiler's output, Harmony's own
      // errors) reads as its text; `localizedDescription` hides the others'
      // cases (a bare "error 1"), so they read as themselves.
      if let described = error as? any LocalizedError, let text = described.errorDescription {
        return "Failed: \(text)"
      }
      return "Failed: \(error)"
    }
  }

  private func syncWorkspace(timeout: Int64) async throws -> String {
    let interfaces = try await HSRScriptCompiler.shared.installedInterfaces()
    let installed = Set(interfaces.map(\.app))
    return try await WorkspaceSyncRunner.run(installed: installed) { app in
      let request = WorkspaceSyncHostRequest(
        plugin: app, operation: "sync", payload: try JSONEncoder().encode(HSRPackageRequest()), appID: app)
      let response = try await serve(try JSONEncoder().encode(request), timeout: timeout)
      guard let bytes = Data(base64Encoded: response) else { throw WorkspaceSyncRunner.Failure.invalidAnswer(app) }
      let answer = try JSONDecoder().decode(HSRHostResponse.self, from: bytes)
      if let error = answer.error { throw WorkspaceSyncRunner.Failure.host(app, error) }
      guard let payload = answer.payload else { throw WorkspaceSyncRunner.Failure.invalidAnswer(app) }
      let result = try JSONDecoder().decode(HSRCommandResult.self, from: payload)
      return WorkspaceSyncRunner.Result(exitCode: result.exitCode, output: result.output)
    }
  }

  /// The existing HSR host ABI, sent to the selected App's plugin.
  private struct WorkspaceSyncHostRequest: Encodable {
    var plugin: String
    var component = "plugin"
    var operation: String
    var payload: Data
    var appID: String
  }

  private func run(
    _ script: String, patches: [HSRTextReplacement], timeout: Int64, monitor: Bool = false
  ) async throws -> String {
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
    let fuel = min(UInt64(timeout) * HSRWasmModule.fuelPerSecond, HSRWasmModule.defaultFuel)
    let cancellation = HSRCancellationToken()
    let (events, sink) = AsyncStream.makeStream(of: LiveOutputEvent.self)
    let installed = try await HSRScriptCompiler.shared.installedInterfaces()
    let capabilities = router(timeout: timeout, cancellation: cancellation, installed: installed) { sink.yield(.chunk($0)) }
    return try await withTaskCancellationHandler {
      try await withThrowingTaskGroup(of: Void.self) { group in
        group.addTask {
          try await Self.streamLiveOutput(events, call: call, monitor: monitor, logger: logger) {
            try await connection.progressTunnelCall($0)
          }
        }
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
        let result: String
        do {
          result = try await module.runWASI(in: folder, fuel: fuel, capabilities: capabilities)
        } catch {
          logger.warning("script execution failed", metadata: ["call": "\(call)", "error": "\(error)"])
          sink.finish()
          _ = try await group.next()
          throw error
        }
        sink.finish()
        _ = try await group.next()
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
  /// Monitor batches stay pending until acknowledged. A retry keeps the
  /// same sequence, so an acknowledgement lost in transit cannot duplicate
  /// the event. The final batch is flushed before the call finishes.
  static func streamLiveOutput(
    _ events: AsyncStream<LiveOutputEvent>, call: String, monitor: Bool, logger: Logger,
    send: @Sendable (TunnelCallProgress) async throws -> Void
  ) async throws {
    var bytes = Data()
    var changed = false
    var lines = MonitorLines()
    var sequence: Int64 = 0
    var pending: TunnelCallProgress?

    func sendPending() async throws {
      if pending == nil, changed {
        let completed = monitor ? lines.takeCompleted() : []
        pending = TunnelCallProgress(
          call: call, output: String(decoding: bytes, as: UTF8.self), at: TunnelAgent.now(),
          lines: completed.isEmpty ? nil : completed, sequence: monitor ? sequence : nil)
        changed = false
      }
      guard let batch = pending else { return }
      try await send(batch)
      pending = nil
      if monitor { sequence += 1 }
    }

    for await event in events {
      switch event {
      case .chunk(let chunk):
        if monitor { lines.append(chunk) }
        bytes.append(chunk)
        // Four bytes a character at most: this keeps every character the
        // server keeps.
        let keep = TunnelCallRecord.liveOutputLimit * 4
        if bytes.count > keep { bytes = Data(bytes.suffix(keep)) }
        changed = true
      case .tick:
        do {
          try await sendPending()
        } catch is CancellationError {
          throw CancellationError()
        } catch {
          logger.warning(
            "live output not sent; batch remains pending", metadata: ["call": "\(call)", "error": "\(error)"])
        }
      }
    }
    if monitor, lines.finish() { changed = true }
    while pending != nil || changed {
      try Task.checkCancellation()
      do {
        try await sendPending()
      } catch is CancellationError {
        throw CancellationError()
      } catch {
        logger.warning(
          "final live output not sent", metadata: ["call": "\(call)", "error": "\(error)"])
        if !monitor { return }
        try await Task.sleep(for: Self.progressInterval)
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
    let installed = try await HSRScriptCompiler.shared.installedInterfaces()
    let capabilities = router(timeout: timeout, cancellation: cancellation, forwards: false, installed: installed)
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

  /// The HSR host for one call: App data through this connection, calls
  /// `on:` another machine forwarded through it unless `forwards` is false,
  /// and tool discovery over the `installed` Apps' interfaces.
  private func router(
    timeout: Int64, cancellation: HSRCancellationToken, forwards: Bool = true,
    installed: [HSRInstalledApps.Interface], liveOutput: (@Sendable (Data) -> Void)? = nil
  ) -> HSRCapabilityRouter {
    let conversation = conversation
    let bridge = HSRConnectionBridge(
      connection: connection, timeoutSeconds: timeout, cancellation: cancellation, conversation: conversation,
      workFolder: folder, hasFolder: hasFolder)
    var relay: (@Sendable (String, Data) throws -> Data)?
    var botData: (@Sendable (Data) throws -> Data)?
    if forwards {
      // Only a local script receives this capability. A forwarded request
      // has already lost its “on” field when it reaches the receiving host.
      botData = { bytes in try bridge.call(appID: "", operation: "bots.perform", payload: bytes) }
      relay = { target, request in
        try bridge.relay(machine: target, request: request, conversation: conversation)
      }
    }
    return HSRCapabilityRouter(
      workFolder: folder, timeoutSeconds: timeout, botData: botData, appData: bridge.call, relay: relay,
      localMachine: machine, liveOutput: liveOutput, cancellation: cancellation, installedApps: installed)
  }
}

private enum HSRRunnerError: Error, Sendable, LocalizedError {
  case workFolderUnavailable(String)
  case requestMissing

  var errorDescription: String? {
    switch self {
    case .requestMissing:
      "The forwarded call has no request."
    case .workFolderUnavailable(let path):
      "The selected Work folder is unavailable: \(path)."
    }
  }
}

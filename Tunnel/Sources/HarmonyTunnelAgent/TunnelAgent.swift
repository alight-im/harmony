import AlightAccountSessions
import Foundation
import HarmonyClient
import HarmonyCore
import HarmonyHSR
import HarmonyTunnelConfiguration
import KwiftDB
import KwiftDBQUIC
import Kten
import Logging

/// The `harmony-tunnel` agent: a replica of the person's data that takes the
/// tool calls sent to this computer, runs them and writes their answers back
/// (docs/DATA.md, Tunnel).
///
/// It talks to the server through sync, like the apps, and opens a stream
/// beside it for each model request the server sends through this computer
/// (docs/apps Data, Model requests through the tunnel). The Mac app's
/// agent signs in with the device's key from ``TunnelCredentials``; a
/// standalone tunnel with the computer's Alight Account (``TunnelIdentity``).
public struct TunnelAgent: Sendable {
  /// How often the agent says it is running.
  static let heartbeat = Duration.seconds(20)

  let identity: TunnelIdentity
  let logger: Logger

  public init(identity: TunnelIdentity, logger: Logger = Logger(label: "harmony.tunnel")) {
    self.identity = identity
    self.logger = logger
  }

  /// Serves calls until cancelled.
  ///
  /// - Throws: When the credentials or settings cannot be read or the
  ///   replica cannot be opened.
  public func run() async throws {
    let endpoint = try identity.endpoint()
    let signIn = identity.signIn
    let directory = HarmonySupport.harmony
      .appending(path: "tunnel", directoryHint: .isDirectory)
      .appending(path: endpoint.device, directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let replica = try await Replica.harmony(in: directory.appending(path: "replica", directoryHint: .isDirectory))
    let trust: SyncTrust = endpoint.trustRoots.map { .roots(path: $0) } ?? .systemRoots
    let transport = QUICSyncTransport(replica: replica, host: endpoint.host, port: endpoint.port, trust: trust)
    let connection = HarmonyConnection(
      replica: replica, tracking: try ConversationTracking(directory: directory), transport: transport,
      credentials: signIn)
    let providers = ProviderTransport()
    // The computer keeps every enabled App's `.hsr` in `~/.harmony/plugins`,
    // where Work's HSR runtime loads them (PLUGIN_ARCHITECTURE.md, Every
    // device has every App).
    let files = FileTransfer(
      base: FileTransfer.base(forSyncHost: endpoint.host), credentials: signIn,
      directory: directory.appending(path: "files", directoryHint: .isDirectory))
    let apps = AppFolder(files: files)
    logger.info(
      "tunnel starting",
      metadata: ["device": "\(endpoint.device)", "host": "\(endpoint.host)", "sign-in": "\(identity.kind)"])
    // Commands and Apps' tools run with the person's login environment; a
    // failure to read it is logged, and they fall back to this agent's own.
    switch HSRLoginEnvironment.current {
    case .success(let environment):
      logger.info("login environment read", metadata: ["path": "\(environment["PATH"] ?? "")"])
    case .failure(let error):
      logger.error("login environment unavailable; using the agent's", metadata: ["error": "\(error)"])
    }
    await withDiscardingTaskGroup { group in
      group.addTask { await connection.run() }
      group.addTask { await beat(connection, device: endpoint.device) }
      group.addTask { await serve(connection, device: endpoint.device, over: transport, providers: providers) }
      group.addTask { await apps.follow(connection) }
      group.addTask { await warmUpScripts() }
    }
    try await connection.close()
    try await providers.close()
  }

  /// Prepares the script package at start, so the first Work script does not
  /// wait for SwiftPM's whole build; a failure is logged, and the first
  /// script then builds it as before.
  private func warmUpScripts() async {
    let started = ContinuousClock.now
    do {
      try await HSRScriptCompiler.shared.warmUp()
      logger.info("scripts ready", metadata: ["took": "\(ContinuousClock.now - started)"])
    } catch is CancellationError {
      logger.info("script warm-up stopped: cancelled")
    } catch {
      logger.warning("script warm-up failed", metadata: ["error": "\(error)"])
    }
  }

  /// Every ``heartbeat``: logs whether the sync link is connected, so a dead
  /// link shows in the log, and while it is, writes `seen` so the server knows
  /// the computer is online.
  private func beat(_ connection: HarmonyConnection, device: String) async {
    await withDiscardingTaskGroup { group in
      // Apart from `seen`, whose write waits for the server's answer and so
      // stalls while the link is down.
      group.addTask { await report(connection) }
      group.addTask { await markSeen(connection, device: device) }
    }
  }

  /// Logs the connection's state every ``heartbeat``.
  private func report(_ connection: HarmonyConnection) async {
    while !Task.isCancelled {
      let state = await connection.currentState
      logger.info("heartbeat", metadata: ["connected": "\(state == .connected)", "connection": "\(state)"])
      do { try await Task.sleep(for: Self.heartbeat) } catch { return }
    }
  }

  /// Writes `seen` every ``heartbeat`` while connected; a `seen` written
  /// offline would only reach the server stale, after the next one.
  /// With it, the declared host tools of the installed Apps this computer
  /// has and lacks (PLUGIN_ARCHITECTURE.md, Required host tools).
  private func markSeen(_ connection: HarmonyConnection, device: String) async {
    var declared = DeclaredHostTools()
    while !Task.isCancelled {
      if await connection.currentState == .connected {
        let report = declared.report(logger: logger)
        do {
          try await connection.markTunnelSeen(TunnelSeen(
            device: device, at: Self.now(), hostTools: report?.found, missingTools: report?.missing))
        } catch is CancellationError {
          return
        } catch {
          logger.warning("heartbeat failed", metadata: ["error": "\(error)"])
        }
      }
      do { try await Task.sleep(for: Self.heartbeat) } catch { return }
    }
  }

  /// Follows the device's calls: runs each queued one, stops each one the
  /// server cancelled, and answers calls a previous run of the agent left
  /// running.
  private func serve(
    _ connection: HarmonyConnection, device: String, over transport: QUICSyncTransport, providers: ProviderTransport
  ) async {
    await withDiscardingTaskGroup { group in
      var running: [String: AsyncStream<Void>.Continuation] = [:]
      do {
        logger.info("following calls", metadata: ["device": "\(device)"])
        for try await calls in connection.tunnelCalls(device).values {
          // Calls change rarely: each change is worth a line.
          logger.info(
            "calls", metadata: ["states": "\(calls.map { "\($0.call.prefix(8))=\($0.state)" }.joined(separator: ","))"])
          // Each new call once, so a call that never runs shows whether it
          // ever reached this computer.
          for call in calls where running[call.call] == nil && call.state == .queued {
            logger.info("call seen", metadata: ["call": "\(call.call)", "state": "\(call.state)"])
          }
          for call in calls {
            switch call.state {
            case .queued where running[call.call] == nil:
              let (stop, signal) = AsyncStream.makeStream(of: Void.self)
              running[call.call] = signal
              group.addTask { await execute(call, until: stop, on: connection, over: transport, providers: providers) }
            case .running where running[call.call] == nil:
              running[call.call] = AsyncStream.makeStream(of: Void.self).continuation
              let finish = TunnelCallFinish(
                call: call.call, output: "The computer's tunnel restarted while this ran; it may not have finished.",
                at: Self.now(), failed: call.input.tool == TunnelTool.syncWorkspace.rawValue ? true : nil)
              group.addTask {
                do {
                  try await connection.finishTunnelCall(finish)
                } catch {
                  logger.warning("finish failed", metadata: ["call": "\(finish.call)", "error": "\(error)"])
                }
              }
            case .cancelled:
              if let signal = running[call.call] {
                signal.yield()
                signal.finish()
              }
            default:
              break
            }
          }
          let listed = Set(calls.map(\.call))
          running = running.filter { listed.contains($0.key) }
        }
      } catch is CancellationError {
        logger.info("calls subscription cancelled")
      } catch {
        logger.error("calls subscription ended", metadata: ["error": "\(error)"])
      }
    }
  }

  /// Claims `call`, runs it until it ends or `stop` yields, and answers it.
  private func execute(
    _ call: TunnelCallRecord, until stop: AsyncStream<Void>, on connection: HarmonyConnection,
    over transport: QUICSyncTransport, providers: ProviderTransport
  ) async {
    let claimed: TunnelCallRecord?
    do {
      claimed = try await connection.claimTunnelCall(TunnelCallClaim(call: call.call, at: Self.now()))
    } catch {
      logger.warning("claim failed", metadata: ["call": "\(call.call)", "error": "\(error)"])
      return
    }
    guard let claimed else { return }
    logger.info("running call", metadata: ["call": "\(call.call)", "tool": "\(claimed.input.tool)"])
    let started = ContinuousClock.now
    let runner = TunnelCallRunner(
      folder: claimed.folder, connection: connection, machine: TunnelDeviceRecord.machine(of: claimed.device),
      conversation: claimed.conversation, call: claimed.call, logger: logger)
    let isSync = claimed.input.tool == TunnelTool.syncWorkspace.rawValue
    let result: TunnelExecution? = await withTaskGroup(of: TunnelExecution?.self) { group in
      group.addTask {
        do {
          if claimed.input.tool == TunnelTool.modelRelay.rawValue {
            try await relay(claimed.input, over: transport, providers: providers)
            return TunnelExecution(output: "")
          }
          return TunnelExecution(output: try await runner.run(claimed.input), failed: isSync ? false : nil)
        } catch is CancellationError {
          // Stopped by the server's cancel: no answer to write.
          return nil
        } catch {
          logger.warning("tunnel call failed", metadata: ["call": "\(call.call)", "error": "\(error)"])
          let reason = (error as? any LocalizedError)?.errorDescription ?? "\(error)"
          return TunnelExecution(output: "Failed: \(reason)", failed: isSync ? true : nil)
        }
      }
      group.addTask {
        for await _ in stop { return nil }
        // The call left the list without being cancelled: keep running until
        // the run ends and cancels this task.
        do {
          while true { try await Task.sleep(for: .seconds(3_600)) }
        } catch {
          return nil
        }
      }
      let first = await group.next() ?? nil
      group.cancelAll()
      return first
    }
    guard let result else {
      logger.info("call cancelled", metadata: ["call": "\(call.call)", "took": "\(ContinuousClock.now - started)"])
      return
    }
    // `HSR.loadTools` marks what it loaded with a line of its own: the names
    // go with the answer, the line out of the output. A bash command's
    // output is only text: it never loads tools (docs/BASH_MODE.md).
    var loaded: [String] = []
    var kept: [Substring] = []
    let readsMarkers = claimed.input.tool != TunnelTool.bash.rawValue
    for line in result.output.split(separator: "\n", omittingEmptySubsequences: false) {
      if readsMarkers, line.hasPrefix(HSRLoadedToolsMarker.prefix) {
        loaded += line.dropFirst(HSRLoadedToolsMarker.prefix.count).split(separator: ",").map(String.init)
      } else {
        kept.append(line)
      }
    }
    let finish = TunnelCallFinish(
      call: call.call, output: kept.joined(separator: "\n"), loaded: loaded.isEmpty ? nil : loaded,
      at: Self.now(), failed: result.failed)
    do {
      try await connection.finishTunnelCall(finish)
      // From picking the call up to its answer: the time a person waits on
      // this computer (PLUGIN_ARCHITECTURE.md, Script speed).
      logger.info(
        "call finished",
        metadata: ["call": "\(call.call)", "tool": "\(claimed.input.tool)", "took": "\(ContinuousClock.now - started)"])
    } catch {
      logger.warning("finish failed", metadata: ["call": "\(call.call)", "error": "\(error)"])
    }
  }

  /// Sends the model request a call names to its provider and streams the
  /// answer back to the server.
  private func relay(
    _ input: TunnelCallInput, over transport: QUICSyncTransport, providers: ProviderTransport
  ) async throws {
    guard let encoded = input.request,
      let reservation = UUID(uuidString: try KtenDecoder().decode(ModelRelayHello.self, from: encoded).reservation)
    else { throw ModelRelayAnswer.Failure.invalidRequest }
    try await ModelRelayAnswer.serve(reservation, on: transport, through: providers)
  }

  static func now() -> Int64 { Int64(Date().timeIntervalSince1970 * 1000) }
}

private struct TunnelExecution: Sendable {
  var output: String
  var failed: Bool?
}

/// The installed Apps' `HostTools`, read again only when the plugin folders'
/// `.hsr` files change; whether each tool is on the login `PATH` is checked
/// on every heartbeat, so installing one shows within a beat.
struct DeclaredHostTools {
  private var files: [String: Date] = [:]
  private var installed: [HSRInstalledApps.Interface] = []

  /// Nil when the installed Apps cannot be read: the heartbeat then leaves
  /// the last report as it was.
  mutating func report(logger: Logger) -> (found: [String], missing: [String])? {
    do {
      let current = try HSRInstalledApps.files(in: HSRInstalledApps.directories)
      var stamps: [String: Date] = [:]
      for file in current {
        let path = file.path(percentEncoded: false)
        stamps[path] = try FileManager.default.attributesOfItem(atPath: path)[.modificationDate] as? Date ?? Date()
      }
      if stamps != files {
        installed = try HSRInstalledApps.interfaces(in: HSRInstalledApps.directories)
        files = stamps
      }
      return HSRHostTools.report(of: installed)
    } catch {
      logger.warning("host tools unread", metadata: ["error": "\(error)"])
      return nil
    }
  }
}

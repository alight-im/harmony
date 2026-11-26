import Foundation
import Logging
import Network

/// A one-shot HTTP listener on the device's loopback interface that catches
/// an OAuth redirect (docs/DATA.md, Model logins): the browser's request to
/// the callback path is answered with a page saying to return to Harmony,
/// and its URL is handed back.
///
/// `NWListener` and `NWConnection` report through handlers on a dispatch
/// queue; they are bridged to async streams and continuations here.
final class LoopbackCallbackListener: Sendable {
  /// The port the listener is bound to.
  let port: UInt16
  private let listener: NWListener
  private let connections: AsyncStream<NWConnection>

  private static let logger = Logger(label: "harmony.loopback-callback")

  private init(port: UInt16, listener: NWListener, connections: AsyncStream<NWConnection>) {
    self.port = port
    self.listener = listener
    self.connections = connections
  }

  /// Starts listening on `port`, or on any free port when nil, accepting
  /// connections from this device only.
  static func open(port requested: UInt16?) async throws -> LoopbackCallbackListener {
    let parameters = NWParameters.tcp
    parameters.acceptLocalOnly = true
    parameters.allowLocalEndpointReuse = true
    let listener = try NWListener(using: parameters, on: requested.flatMap(NWEndpoint.Port.init(rawValue:)) ?? .any)
    let (connections, accepted) = AsyncStream.makeStream(of: NWConnection.self)
    let (states, changed) = AsyncStream.makeStream(of: NWListener.State.self)
    listener.newConnectionHandler = { accepted.yield($0) }
    listener.stateUpdateHandler = { state in
      changed.yield(state)
      if case .cancelled = state {
        accepted.finish()
        changed.finish()
      }
    }
    listener.start(queue: .global(qos: .userInitiated))
    for await state in states {
      switch state {
      case .ready:
        guard let port = listener.port?.rawValue else { continue }
        return LoopbackCallbackListener(port: port, listener: listener, connections: connections)
      case .failed(let error):
        listener.cancel()
        throw error
      case .cancelled:
        throw CancellationError()
      default:
        continue
      }
    }
    listener.cancel()
    throw CancellationError()
  }

  /// The URL of the first request for `path`. Other requests, such as the
  /// browser's favicon, get a 404; connections are served side by side, so
  /// one the browser opens early and leaves idle holds nothing up.
  func callback(path: String) async throws -> URL {
    let (found, report) = AsyncStream.makeStream(of: URL.self)
    return try await withThrowingTaskGroup(of: Void.self) { group in
      group.addTask { [connections, port] in
        await withTaskGroup(of: Void.self) { serving in
          for await connection in connections {
            serving.addTask {
              if let url = await Self.serve(connection, path: path, port: port) { report.yield(url) }
            }
          }
        }
      }
      defer { group.cancelAll() }
      for await url in found { return url }
      throw CancellationError()
    }
  }

  /// Stops listening.
  func close() {
    listener.cancel()
  }

  /// Answers one connection's request; the request URL when it is for `path`.
  private static func serve(_ connection: NWConnection, path: String, port: UInt16) async -> URL? {
    await withTaskCancellationHandler {
      connection.start(queue: .global(qos: .userInitiated))
      defer { connection.cancel() }
      let target: String
      do {
        guard let requested = try await requestTarget(on: connection) else { return nil }
        target = requested
      } catch {
        Self.logger.warning("could not read the callback request", metadata: ["error": "\(error)"])
        return nil
      }
      let matches = URLComponents(string: target)?.path == path
      do {
        try await send(matches ? Self.returnPage : Self.notFound, on: connection)
      } catch {
        Self.logger.warning("could not answer the callback request", metadata: ["error": "\(error)"])
      }
      return matches ? URL(string: "http://127.0.0.1:\(port)\(target)") : nil
    } onCancel: {
      connection.cancel()
    }
  }

  /// The target of the request line (`GET <target> HTTP/1.1`), read once the
  /// header is complete.
  private static func requestTarget(on connection: NWConnection) async throws -> String? {
    var header = Data()
    while header.count < 64 * 1024 {
      guard let chunk = try await receive(on: connection) else { break }
      header.append(chunk)
      if header.firstRange(of: Data("\r\n\r\n".utf8)) != nil { break }
    }
    let line = String(decoding: header, as: UTF8.self).split(separator: "\r\n", maxSplits: 1).first ?? ""
    let parts = line.split(separator: " ")
    guard parts.count >= 2, parts[0] == "GET" else { return nil }
    return String(parts[1])
  }

  private static func receive(on connection: NWConnection) async throws -> Data? {
    try await withCheckedThrowingContinuation { continuation in
      connection.receive(minimumIncompleteLength: 1, maximumLength: 16 * 1024) { data, _, isComplete, error in
        if let error {
          continuation.resume(throwing: error)
        } else if let data, !data.isEmpty {
          continuation.resume(returning: data)
        } else {
          continuation.resume(returning: isComplete ? nil : Data())
        }
      }
    }
  }

  private static func send(_ response: Data, on connection: NWConnection) async throws {
    try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
      connection.send(content: response, completion: .contentProcessed { error in
        if let error { continuation.resume(throwing: error) } else { continuation.resume() }
      })
    }
  }

  private static func response(status: String, body: String) -> Data {
    let body = Data(body.utf8)
    let head = "HTTP/1.1 \(status)\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
    return Data(head.utf8) + body
  }

  private static let returnPage = response(
    status: "200 OK",
    body: """
      <!doctype html><meta name="viewport" content="width=device-width"><title>Harmony</title>
      <body style="font: -apple-system-body; text-align: center; padding: 3em 1em">
      <h2>Signed in</h2><p>Return to Harmony to finish.</p></body>
      """)

  private static let notFound = response(status: "404 Not Found", body: "")
}

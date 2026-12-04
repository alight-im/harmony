import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Follows a reply on the server, reconnecting from where it was until the
/// reply ends.
public struct ReplyFollower: Sendable {
  private let base: URL
  private let token: @Sendable () async throws -> String
  /// How long to wait before dialing again after a connection is lost.
  private let retryDelay: Duration
  /// The longest silence, heartbeats included, before a connection counts
  /// as lost.
  private let silenceLimit: TimeInterval

  public init(base: URL, token: @escaping @Sendable () async throws -> String,
              retryDelay: Duration = .milliseconds(250), silenceLimit: TimeInterval = 15) {
    self.base = base
    self.token = token
    self.retryDelay = retryDelay
    self.silenceLimit = silenceLimit
  }

  /// Gives `receive` every event of `reply` from number `start` on, each
  /// once and in order, and returns after the one that ends it.
  ///
  /// A lost connection is dialed again from the next event wanted.
  /// `lostConnection` is told why, each time. Throws
  /// ``ReplyStreamError/unknownReply`` when the server no longer holds the
  /// reply, and ``ReplyStreamError/refused(status:)`` when it will not answer.
  public func follow(
    _ reply: String, from start: Int = 0,
    lostConnection: @Sendable (any Error) -> Void = { _ in },
    receive: @Sendable (ReplyEvent) async throws -> Void
  ) async throws {
    var next = start
    while true {
      try Task.checkCancellation()
      var request = URLRequest(url: base.appending(path: "replies").appending(path: reply)
        .appending(queryItems: [URLQueryItem(name: "from", value: String(next))]))
      request.setValue("Bearer \(try await token())", forHTTPHeaderField: "Authorization")
      request.timeoutInterval = silenceLimit
      let connection = ReplyConnection(request)
      defer { connection.cancel() }
      var buffer = Data()
      do {
        for try await data in connection.data {
          buffer.append(data)
          for event in try ReplyFrame.decode(&buffer) {
            try await receive(event)
            next += 1
            if case .ended = event { return }
          }
        }
      } catch let error as URLError where error.code != .cancelled {
        lostConnection(error)
      }
      try await Task.sleep(for: retryDelay)
    }
  }
}

/// One streaming request: the response body as it arrives.
private struct ReplyConnection: Sendable {
  let data: AsyncThrowingStream<Data, any Error>
  private let sink: AsyncThrowingStream<Data, any Error>.Continuation
  private let task: URLSessionDataTask
  private let session: URLSession

  init(_ request: URLRequest) {
    (data, sink) = AsyncThrowingStream.makeStream(of: Data.self)
    let delegate = Delegate(sink)
    session = URLSession(configuration: .ephemeral, delegate: delegate, delegateQueue: nil)
    task = session.dataTask(with: request)
    task.resume()
  }

  func cancel() {
    task.cancel()
    session.invalidateAndCancel()
  }

  private final class Delegate: NSObject, URLSessionDataDelegate, Sendable {
    let sink: AsyncThrowingStream<Data, any Error>.Continuation

    init(_ sink: AsyncThrowingStream<Data, any Error>.Continuation) { self.sink = sink }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void) {
      let status = (response as? HTTPURLResponse)?.statusCode ?? 0
      guard status == 200 else {
        sink.finish(throwing: status == 404 ? ReplyStreamError.unknownReply : ReplyStreamError.refused(status: status))
        completionHandler(.cancel)
        return
      }
      completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
      sink.yield(data)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
      sink.finish(throwing: error)
    }
  }
}

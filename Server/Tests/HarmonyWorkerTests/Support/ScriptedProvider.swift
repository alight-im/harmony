import AI
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// A gate a scripted response or tool waits at until a test opens it.
///
/// Waiting ends when the gate opens or the waiting task is cancelled.
struct Latch: Sendable {
  private let stream: AsyncStream<Void>
  private let continuation: AsyncStream<Void>.Continuation

  init() {
    (stream, continuation) = AsyncStream.makeStream(of: Void.self)
  }

  func open() { continuation.finish() }

  func wait() async { for await _ in stream {} }
}

/// One step of a scripted response body.
enum WireStep: Sendable {
  /// One server-sent event, delivered as one chunk.
  case event(String)
  /// The body stalls here until the latch opens.
  case pause(Latch)
}

/// What the scripted provider answers to one request.
enum ScriptedResponse: Sendable {
  /// A 200 event stream.
  case stream([WireStep])
  /// An error status with a body.
  case status(Int, body: String)
}

/// A provider transport that replays scripted responses, in order, repeating
/// the last one, and counts the requests it served. No network is touched.
actor ScriptedProvider: HTTPTransport {
  private var responses: [ScriptedResponse]
  private(set) var requests = 0
  /// The body of every request served, as text, in order.
  private(set) var bodies: [String] = []

  init(_ responses: [ScriptedResponse]) {
    self.responses = responses
  }

  func open(_ request: URLRequest) async throws -> HTTPResponse {
    requests += 1
    bodies.append(String(decoding: request.httpBody ?? Data(), as: UTF8.self))
    let response = responses.count > 1 ? responses.removeFirst() : responses[0]
    switch response {
    case .stream(let steps):
      let playback = Playback(steps)
      return HTTPResponse(
        head: HTTPResponseHead(status: 200, headers: ["Content-Type": "text/event-stream"]),
        body: AsyncThrowingStream<Data, any Error>(unfolding: { try await playback.next() })
      )
    case .status(let code, let body):
      let (stream, continuation) = AsyncThrowingStream<Data, any Error>.makeStream()
      continuation.yield(Data(body.utf8))
      continuation.finish()
      return HTTPResponse(head: HTTPResponseHead(status: code, headers: ["Content-Type": "application/json"]), body: stream)
    }
  }
}

/// Plays a response body's steps one chunk at a time.
private actor Playback {
  private var steps: ArraySlice<WireStep>

  init(_ steps: [WireStep]) { self.steps = steps[...] }

  /// The next chunk, or nil at the end. A pause waits for its latch and
  /// throws when the consumer was cancelled meanwhile.
  func next() async throws -> Data? {
    while let step = steps.popFirst() {
      switch step {
      case .event(let text):
        return Data(text.utf8)
      case .pause(let latch):
        await latch.wait()
        try Task.checkCancellation()
      }
    }
    return nil
  }
}

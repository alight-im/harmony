import Foundation
import Hummingbird
import NIOCore
import ReplyStream

/// `GET replies/{reply}?from=n`: the account's reply from event `n` on, live,
/// as ``ReplyFrame`` bytes.
public struct ReplyRoutes: Sendable {
  private let relay: ReplyRelay
  private let heartbeat: Duration
  /// The account a request's bearer token signs in; throws when it does not.
  private let account: @Sendable (_ token: String) async throws -> String

  public init(relay: ReplyRelay, heartbeat: Duration = .seconds(5),
              account: @escaping @Sendable (_ token: String) async throws -> String) {
    self.relay = relay
    self.heartbeat = heartbeat
    self.account = account
  }

  public func add(to router: Router<some RequestContext>) {
    router.get("replies/{reply}") { request, context in
      let header = request.headers[.authorization] ?? ""
      guard header.hasPrefix("Bearer ") else { throw HTTPError(.unauthorized) }
      let owner = try await account(String(header.dropFirst("Bearer ".count)))
      let reply = try context.parameters.require("reply")
      let from = request.uri.queryParameters["from"].flatMap { Int($0) } ?? 0
      guard from >= 0 else { throw HTTPError(.badRequest, message: "`from` is an event number") }
      guard await relay.holds(reply, of: owner) else { throw HTTPError(.notFound) }
      return Response(status: .ok, headers: [.contentType: "application/octet-stream"], body: body(reply, of: owner, from: from))
    }
  }

  private func body(_ reply: String, of owner: String, from: Int) -> ResponseBody {
    let (relay, heartbeat) = (relay, heartbeat)
    return ResponseBody { writer in
      let (frames, sink) = AsyncThrowingStream.makeStream(of: Data.self)
      try await withThrowingTaskGroup(of: Void.self) { group in
        group.addTask {
          var index = from
          do {
            while let event = try await relay.event(index, of: reply, owner: owner) {
              sink.yield(ReplyFrame.encode(event))
              index += 1
            }
            sink.finish()
          } catch {
            sink.finish(throwing: error)
          }
        }
        group.addTask {
          while true {
            try await Task.sleep(for: heartbeat)
            sink.yield(ReplyFrame.heartbeat)
          }
        }
        for try await frame in frames { try await writer.write(ByteBuffer(bytes: frame)) }
        group.cancelAll()
      }
      try await writer.finish(nil)
    }
  }
}

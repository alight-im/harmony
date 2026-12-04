import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Hummingbird
import Kten
import NIOCore
import ReplyStream

private struct CopiesHeld: Codable { var count: Int }
private struct TakeOver: Codable { var term: UInt64 }
private struct HeldReplies: Codable { var replies: [HeldReply] }
private struct Saved: Codable {
  var owner: String
  var reply: String
  var term: UInt64
}

/// Another server of the group, reached over HTTPS.
public struct RemoteReplyMember: ReplyMember {
  private let base: URL
  private let secret: String
  private let session: URLSession
  private let timeout: TimeInterval

  /// - Parameters:
  ///   - secret: The group's shared secret.
  ///   - timeout: How long one request may take before the member counts as
  ///     not having answered.
  public init(base: URL, secret: String, session: URLSession = URLSession(configuration: .ephemeral),
              timeout: TimeInterval = 5) {
    self.base = base
    self.secret = secret
    self.session = session
    self.timeout = timeout
  }

  public func keep(_ copy: ReplyCopy) async throws -> Int {
    try KtenDecoder().decode(CopiesHeld.self, from: try await send("keep", copy)).count
  }

  public func held(term: UInt64) async throws -> [HeldReply] {
    try KtenDecoder().decode(HeldReplies.self, from: try await send("held", TakeOver(term: term))).replies
  }

  public func drop(_ reply: String, of owner: String, term: UInt64) async throws {
    _ = try await send("drop", Saved(owner: owner, reply: reply, term: term))
  }

  private func send(_ path: String, _ body: some Encodable) async throws -> Data {
    var request = URLRequest(url: base.appending(path: "reply-copies").appending(path: path))
    request.httpMethod = "POST"
    request.timeoutInterval = timeout
    request.setValue("Bearer \(secret)", forHTTPHeaderField: "Authorization")
    request.httpBody = try KtenEncoder().encode(body)
    let (data, response) = try await session.data(for: request)
    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
    switch status {
    case 200: return data
    case 409: throw ReplyStreamError.staleLeader
    default: throw ReplyStreamError.refused(status: status)
    }
  }
}

/// `POST reply-copies/{keep,held,drop}`: how the other servers of the group
/// reach this one's copies. Only the group's secret opens them.
public struct ReplyMemberRoutes: Sendable {
  private let relay: ReplyRelay
  private let secret: String
  private let bodyLimit: Int

  public init(relay: ReplyRelay, secret: String, bodyLimit: Int = 32 << 20) {
    self.relay = relay
    self.secret = secret
    self.bodyLimit = bodyLimit
  }

  public func add(to router: Router<some RequestContext>) {
    let relay = relay
    route("keep", on: router) { (copy: ReplyCopy) in
      try KtenEncoder().encode(CopiesHeld(count: try await relay.keep(copy)))
    }
    route("held", on: router) { (request: TakeOver) in
      try KtenEncoder().encode(HeldReplies(replies: try await relay.held(term: request.term)))
    }
    route("drop", on: router) { (saved: Saved) in
      try await relay.drop(saved.reply, of: saved.owner, term: saved.term)
      return Data()
    }
  }

  private func route<Body: Decodable>(_ path: String, on router: Router<some RequestContext>,
                                      _ answer: @escaping @Sendable (Body) async throws -> Data) {
    let (expected, bodyLimit) = (Array("Bearer \(secret)".utf8), bodyLimit)
    router.post("reply-copies/\(path)") { request, _ in
      // Compared without stopping at the first difference.
      let given = Array((request.headers[.authorization] ?? "").utf8)
      let differences = zip(given, expected).reduce(given.count ^ expected.count) { $0 | Int($1.0 ^ $1.1) }
      guard differences == 0 else { throw HTTPError(.unauthorized) }
      var request = request
      let bytes = try await request.collectBody(upTo: bodyLimit)
      let body = try KtenDecoder().decode(Body.self, from: Data(bytes.readableBytesView))
      do {
        return Response(status: .ok, body: ResponseBody(byteBuffer: ByteBuffer(bytes: try await answer(body))))
      } catch ReplyStreamError.staleLeader {
        throw HTTPError(.conflict, message: ReplyStreamError.staleLeader.description)
      }
    }
  }
}

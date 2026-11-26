import AI
import AsyncHTTPClient
import Foundation
#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif
import NIOCore
import NIOFoundationCompat
import NIOHTTP1

/// The AI SDK's network layer on AsyncHTTPClient, which streams response
/// bodies on every platform the server runs on (FoundationNetworking on
/// Linux cannot).
struct HTTPClientTransport: HTTPTransport {
  /// The client the requests go through.
  let client: HTTPClient

  init(client: HTTPClient = .shared) {
    self.client = client
  }

  /// Sends `request` and returns once the response head has arrived; the
  /// body follows chunk by chunk.
  func open(_ request: URLRequest) async throws -> HTTPResponse {
    guard let url = request.url?.absoluteString else { throw AIError.transport("The request has no URL.") }
    var outgoing = HTTPClientRequest(url: url)
    outgoing.method = HTTPMethod(rawValue: request.httpMethod ?? "GET")
    for (name, value) in request.allHTTPHeaderFields ?? [:] { outgoing.headers.add(name: name, value: value) }
    if let body = request.httpBody { outgoing.body = .bytes(ByteBuffer(data: body)) }
    let response = try await client.execute(outgoing, timeout: .seconds(Int64(request.timeoutInterval.rounded())))
    var headers: [String: String] = [:]
    for (name, value) in response.headers { headers[name] = headers[name].map { "\($0), \(value)" } ?? value }
    let reader = ResponseBodyReader(response.body)
    let body = AsyncThrowingStream<Data, any Error>(unfolding: { try await reader.next() })
    return HTTPResponse(head: HTTPResponseHead(status: Int(response.status.code), headers: headers), body: body)
  }
}

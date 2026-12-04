import AI
import AsyncHTTPClient
import Foundation
import NIOCore
import NIOFoundationCompat
import NIOHTTP1

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

/// This computer's connections to model providers. It streams answers on
/// every platform, and hands a redirect back as the answer instead of
/// following it: a login's token goes only where the request was addressed.
struct ProviderTransport: HTTPTransport {
  private let client = HTTPClient(configuration: .init(redirectConfiguration: .disallow))

  func open(_ request: URLRequest) async throws -> HTTPResponse {
    guard let url = request.url?.absoluteString else { throw AIError.transport("The request has no URL.") }
    var outgoing = HTTPClientRequest(url: url)
    outgoing.method = HTTPMethod(rawValue: request.httpMethod ?? "GET")
    for (name, value) in request.allHTTPHeaderFields ?? [:] { outgoing.headers.add(name: name, value: value) }
    if let body = request.httpBody { outgoing.body = .bytes(ByteBuffer(data: body)) }
    let response = try await client.execute(outgoing, timeout: .seconds(Int64(request.timeoutInterval.rounded())))
    var headers: [String: String] = [:]
    for (name, value) in response.headers { headers[name] = headers[name].map { "\($0), \(value)" } ?? value }
    let reader = Body(response.body)
    let body = AsyncThrowingStream<Data, any Error>(unfolding: { try await reader.next() })
    return HTTPResponse(head: HTTPResponseHead(status: Int(response.status.code), headers: headers), body: body)
  }

  /// Closes the connections once no request uses them.
  func close() async throws { try await client.shutdown() }

  private actor Body {
    private var chunks: HTTPClientResponse.Body.AsyncIterator

    init(_ body: HTTPClientResponse.Body) { chunks = body.makeAsyncIterator() }

    func next() async throws -> Data? {
      var iterator = chunks
      let buffer = try await iterator.next(isolation: self)
      chunks = iterator
      return buffer.map { Data(buffer: $0) }
    }
  }
}

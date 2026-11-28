// Part of the `HSRAWS` script module: in a Work script its folder is one
// module, the runtime every generated AWS service module (`HSRAWSEC2`, …)
// builds on (PLUGIN_ARCHITECTURE.md, Tool discovery).
#if canImport(FoundationEssentials)
  import FoundationEssentials
#else
  import Foundation
#endif

/// An operation's results across all its pages, fetched as they are read:
/// `for try await instance in ec2.instances() { … }`, or `collect()` for all
/// of them. Each page is one CLI call; reading stops when AWS gives no
/// further token.
public struct AWSPaginated<Element: Sendable>: AsyncSequence, Sendable {
  public typealias Failure = any Error

  private let fetch: @Sendable (_ token: String?) async throws -> (items: [Element], next: String?)

  /// The pages of `operation` with `input`: `setToken` puts a page token
  /// into the input, `nextToken` reads the next one from a page, `items`
  /// the elements.
  public init<Input: Encodable & Sendable, Page: Decodable & Sendable>(
    _ context: AWSContext, service: String, operation: String, input: Input, page: Page.Type,
    setToken: @escaping @Sendable (inout Input, String?) -> Void,
    nextToken: @escaping @Sendable (Page) -> String?,
    items: @escaping @Sendable (Page) -> [Element]
  ) {
    fetch = { token in
      var request = input
      setToken(&request, token)
      let page = try await context.send(service, operation, request, as: Page.self)
      return (items(page), nextToken(page))
    }
  }

  public func makeAsyncIterator() -> AsyncIterator {
    AsyncIterator(fetch: fetch)
  }

  /// Every element, or the first `limit`.
  public func collect(limit: Int? = nil) async throws -> [Element] {
    var result: [Element] = []
    for try await element in self {
      if let limit, result.count >= limit { break }
      result.append(element)
    }
    return result
  }

  public struct AsyncIterator: AsyncIteratorProtocol {
    fileprivate let fetch: @Sendable (String?) async throws -> (items: [Element], next: String?)
    private var buffer: [Element] = []
    private var token: String?
    private var finished = false
    /// Tokens already used: a service answering one twice ends the sequence.
    private var seen: Set<String> = []

    fileprivate init(fetch: @escaping @Sendable (String?) async throws -> (items: [Element], next: String?)) {
      self.fetch = fetch
    }

    public mutating func next() async throws -> Element? {
      while buffer.isEmpty {
        guard !finished else { return nil }
        let page = try await fetch(token)
        buffer = page.items.reversed()
        if let next = page.next, !next.isEmpty, seen.insert(next).inserted {
          token = next
        } else {
          finished = true
        }
      }
      return buffer.popLast()
    }
  }
}

import AI
import Foundation
import HarmonyCore
import Logging
import ModelBoard

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

/// List prices from models.dev, read at start and every hour; the last
/// table read is kept when a read fails (docs/DATA.md, Accounts: Spend and
/// the plan's windows).
public actor ModelPrices {
  static let source = URL(string: "https://models.dev/api.json")!
  static let interval = Duration.seconds(3_600)
  static let retry = Duration.seconds(300)

  /// The models.dev provider each service's prices are under.
  static let providers: [Service: String] = [
    .anthropic: "anthropic", .openAI: "openai", .openRouter: "openrouter", .nvidiaNIM: "nvidia",
  ]

  private let transport: any HTTPTransport
  private let logger = Logger(label: "harmony.prices")
  private var table: [Service: [String: ModelPrice]] = [:]

  public init(transport: any HTTPTransport) {
    self.transport = transport
  }

  /// Reads the prices now and then every hour, until cancelled.
  public func run() async {
    while !Task.isCancelled {
      let pause: Duration
      do {
        table = try await read()
        logger.info("prices read", metadata: ["models": "\(table.values.map(\.count).reduce(0, +))"])
        pause = Self.interval
      } catch is CancellationError {
        return
      } catch {
        logger.error("prices not read; keeping the last ones", metadata: ["error": "\(error)"])
        pause = Self.retry
      }
      do { try await Task.sleep(for: pause) } catch { return }
    }
  }

  /// The list price of `route`: its service's price for the remote id, else
  /// ``ModelPrice/unknown``.
  public func price(of route: ModelRoute) -> ModelPrice {
    guard let service = Service(rawValue: route.v2.provider) else { return .unknown }
    return table[service]?[route.v2.model] ?? .unknown
  }

  private func read() async throws -> [Service: [String: ModelPrice]] {
    var request = URLRequest(url: Self.source)
    request.timeoutInterval = 60
    let response = try await transport.open(request)
    var data = Data()
    for try await chunk in response.body { data += chunk }
    guard response.head.status == 200 else {
      throw ModelPricesError.status(response.head.status, String(decoding: data.prefix(300), as: UTF8.self))
    }
    let listing = try JSONDecoder().decode([String: Listing].self, from: data)
    var table: [Service: [String: ModelPrice]] = [:]
    for (service, key) in Self.providers {
      guard let models = listing[key]?.models else { continue }
      table[service] = models.compactMapValues { $0.cost?.price }
    }
    return table
  }

  /// A provider in models.dev's listing; only what pricing needs.
  private struct Listing: Decodable {
    struct Entry: Decodable {
      var cost: Cost?
    }
    /// A price as listed; a model missing input or output has none.
    struct Cost: Decodable {
      var input: Double?
      var output: Double?
      var cacheRead: Double?
      var cacheWrite: Double?

      enum CodingKeys: String, CodingKey {
        case input, output
        case cacheRead = "cache_read"
        case cacheWrite = "cache_write"
      }

      var price: ModelPrice? {
        guard let input, let output else { return nil }
        return ModelPrice(input: input, output: output, cacheRead: cacheRead, cacheWrite: cacheWrite)
      }
    }
    var models: [String: Entry]?
  }
}

/// Why the price list could not be read.
enum ModelPricesError: Error, CustomStringConvertible {
  case status(Int, String)

  var description: String {
    switch self {
    case .status(let status, let body): "models.dev answered \(status): \(body)"
    }
  }
}

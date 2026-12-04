#if os(WASI)
  import FoundationEssentials
#else
  import Foundation
#endif
import HarmonyHSR

/// Private transport for the tunnel's named ACS actions. The script and
/// plugin never construct an HTTP request or choose a destination.
struct ACSSession: Sendable {
  let operation: String
  let send: @Sendable (String, String, [String: String], Data?) async throws -> Data

  func text(
    _ method: String, _ path: String, query: [String: String] = [:], body: Data? = nil
  ) async throws -> String {
    String(decoding: try await send(method, path, query, body), as: UTF8.self)
  }

  /// Decodes a documented ACS control-plane response.
  func decode<Value: Decodable>(
    _ type: Value.Type, _ method: String, _ path: String,
    query: [String: String] = [:], body: [String: ACSBodyValue]? = nil
  ) async throws -> Value {
    let result = try await text(method, path, query: query, body: try body.map(ACSBodyValue.json))
    return try ACSOutput.decode(type, from: result, command: operation)
  }

  /// The items of one control-plane collection page.
  func items<Item: Decodable>(
    _ type: Item.Type, _ path: String, query: [String: String] = [:]
  ) async throws -> [Item] {
    try await decode(ACSList<Item>.self, "GET", path, query: query).items
  }
}

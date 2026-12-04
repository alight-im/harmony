#if os(WASI)
  import FoundationEssentials
#else
  import Foundation
#endif
import HarmonyHSR

/// Sends typed requests to the ACS capability. The host chooses the
/// endpoint, authenticates the SDK, and owns any Work-folder transfers.
struct ACSSession {
  let region: String?
  let send: (String, HSRACSRequest) throws -> Data

  init(region: String?, send: @escaping (String, HSRACSRequest) throws -> Data) throws {
    self.region = try region.map { try CloudArgument.name($0, "region") }
    self.send = send
  }

  /// Calls the SDK's authenticated route transport through the host.
  func call(_ method: String, _ path: String, body: Data? = nil) throws -> String {
    let request = HSRACSRequest(
      region: region, path: path, method: method, body: body.map { String(decoding: $0, as: UTF8.self) })
    return String(decoding: try send("raw", request), as: UTF8.self)
  }

  /// Decodes a documented ACS control-plane response.
  func decode<Value: Decodable>(
    _ type: Value.Type, _ method: String, _ path: String, body: [String: ACSBodyValue]? = nil
  ) throws -> Value {
    let text = try call(method, path, body: try body.map(ACSBodyValue.json))
    return try ACSOutput.decode(type, from: text, command: "\(method) \(path)")
  }

  /// The items of one control-plane collection page.
  func items<Item: Decodable>(_ type: Item.Type, _ path: String) throws -> [Item] {
    try decode(ACSList<Item>.self, "GET", path).items
  }
}

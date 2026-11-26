import Foundation
import HarmonyPluginWire

/// Durable values belonging to this app in the signed-in person's KwiftDB.
///
/// Call ``watch()`` once. The host sends the current values and each change.
/// Use ``save(_:for:)`` for a `Codable` value, or ``save(_:for:)`` with `Data`
/// for an opaque payload. Values are scoped to this app's manifest id.
@MainActor
public enum HarmonyAppData {
  public private(set) static var all: [String: Data] = [:]
  public private(set) static var isLoaded = false

  public static func watch() { HarmonyOutbox.post(.watchAppData) }

  public static func data(for key: String) -> Data? { all[key] }

  public static func value<Value: Decodable>(_ type: Value.Type = Value.self, for key: String) -> Value? {
    guard let data = all[key] else { return nil }
    do {
      return try PluginCodec.decode(type, from: data)
    } catch {
      HarmonyPlugin.log("The stored value for \"\(key)\" could not be decoded as \(Value.self): \(error)")
      return nil
    }
  }

  public static func save(_ data: Data, for key: String) {
    all[key] = data
    HarmonyOutbox.post(.saveAppData(PluginAppData(key: key, value: data, updated: now())))
  }

  public static func save<Value: Encodable>(_ value: Value, for key: String) throws {
    save(try PluginCodec.encode(value), for: key)
  }

  public static func delete(_ key: String) {
    all.removeValue(forKey: key)
    HarmonyOutbox.post(.deleteAppData(key: key))
  }

  static func receive(_ values: [PluginAppData]) {
    all = Dictionary(values.map { ($0.key, $0.value) }, uniquingKeysWith: { $1 })
    isLoaded = true
  }

  private static func now() -> Int64 { Int64((Date().timeIntervalSince1970 * 1000).rounded()) }
}

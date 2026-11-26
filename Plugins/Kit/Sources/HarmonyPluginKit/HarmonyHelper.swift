import Foundation
import HarmonyHSR

/// Synchronous calls to this App's optional, prebuilt Helper module.
/// Harmony loads the Helper with the UI and releases both when the app closes.
@MainActor
public enum HarmonyHelper {
  private static var appID = ""

  static func setAppID(_ id: String) { appID = id }

  public static func call<Request: Encodable, Response: Decodable>(
    _ operation: String, request: Request, as response: Response.Type
  ) throws -> Response {
    guard !appID.isEmpty else { throw HSRPluginCallError.appContextMissing }
    let payload = try JSONEncoder().encode(request)
    let envelope = try JSONEncoder().encode(HSRAppPluginRequest(appID: appID, operation: operation, payload: payload))
    let bytes = try callHelper(envelope)
    let result = try JSONDecoder().decode(HSRHostResponse.self, from: bytes)
    if let error = result.error { throw HSRPluginCallError.failed(error) }
    guard let payload = result.payload else { throw HSRPluginCallError.emptyResponse }
    return try JSONDecoder().decode(Response.self, from: payload)
  }

  private static func callHelper(_ request: Data) throws -> Data {
    #if os(WASI)
      guard request.count <= 256 * 1024 else { throw HSRPluginCallError.requestTooLarge(request.count) }
      var response = [UInt8](repeating: 0, count: 1024 * 1024)
      let count = request.withUnsafeBytes { input in
        response.withUnsafeMutableBytes { output in
          hostHelperCall(input.baseAddress!, Int32(input.count), output.baseAddress!, Int32(output.count))
        }
      }
      guard count >= 0, count <= response.count else { throw HSRPluginCallError.hostCallFailed(count) }
      return Data(response.prefix(Int(count)))
    #else
      throw HSRPluginCallError.hostOnlyInWASM
    #endif
  }
}

#if os(WASI)
  @_extern(wasm, module: "harmony", name: "helper_call")
  private func hostHelperCall(
    _ request: UnsafeRawPointer, _ requestCount: Int32,
    _ response: UnsafeMutableRawPointer, _ responseCapacity: Int32
  ) -> Int32
#endif

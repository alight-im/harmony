#if os(WASI)
  import FoundationEssentials
#else
  import Foundation
#endif

/// Entry point for a prebuilt App HSR plugin. The App implements operations
/// once here; both its UI helper and Work scripts use the same typed handler.
public enum HarmonyHSRPlugin {
  nonisolated(unsafe) private static var handler: (@Sendable (HSRAppPluginRequest) throws -> Data)?

  /// Registers the App's operation handler. A WASM module calls `run` from
  /// `main`, then the host invokes its exported HSR ABI for one operation.
  public static func run(_ handler: @escaping @Sendable (HSRAppPluginRequest) throws -> Data) {
    self.handler = handler
  }

  static func receive(_ bytes: Data) -> Data {
    do {
      guard let handler else { throw HSRPluginRuntimeError.notStarted }
      let request = try HSRWire.decode(HSRAppPluginRequest.self, from: bytes)
      let previousAppID = HSRPluginContext.appID
      HSRPluginContext.appID = request.appID
      defer { HSRPluginContext.appID = previousAppID }
      return try HSRWire.encode(HSRHostResponse(payload: try handler(request), error: nil))
    } catch {
      return HSRHostResponse.encodedFailure(error)
    }
  }
}

#if os(WASI)
  /// Allocates one guest-memory region for the host's request or response.
  @_expose(wasm, "hsr_alloc")
  @_cdecl("hsr_alloc")
  public func hsrPluginAllocate(_ count: Int32) -> Int32 {
    guard count > 0, count <= 1024 * 1024 else { return -1 }
    let pointer = UnsafeMutableRawPointer.allocate(byteCount: Int(count), alignment: 8)
    return Int32(bitPattern: UInt32(truncatingIfNeeded: UInt(bitPattern: pointer)))
  }

  /// Releases a host-provided guest-memory allocation after the host copies
  /// its response.
  @_expose(wasm, "hsr_free")
  @_cdecl("hsr_free")
  public func hsrPluginFree(_ address: Int32) {
    guard let pointer = UnsafeMutableRawPointer(bitPattern: UInt(UInt32(bitPattern: address))) else { return }
    pointer.deallocate()
  }

  /// Handles one HSR operation and writes its encoded result into guest memory.
  @_expose(wasm, "hsr_receive")
  @_cdecl("hsr_receive")
  public func hsrPluginReceive(
    _ requestPointer: Int32, _ requestCount: Int32,
    _ responsePointer: Int32, _ responseCapacity: Int32
  ) -> Int32 {
    guard requestCount > 0, requestCount <= 256 * 1024,
          responseCapacity > 0, responseCapacity <= 1024 * 1024,
          let request = UnsafeMutableRawPointer(bitPattern: UInt(UInt32(bitPattern: requestPointer))),
          let response = UnsafeMutableRawPointer(bitPattern: UInt(UInt32(bitPattern: responsePointer)))
    else { return -1 }
    let input = Data(bytes: request, count: Int(requestCount))
    let output = HarmonyHSRPlugin.receive(input)
    guard output.count <= Int(responseCapacity) else { return -1 }
    output.copyBytes(to: response.assumingMemoryBound(to: UInt8.self), count: output.count)
    return Int32(output.count)
  }
#endif

private enum HSRPluginRuntimeError: Error, LocalizedError {
  case notStarted
  var errorDescription: String? { "The App HSR plugin did not register its operation handler." }
}

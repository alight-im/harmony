import Foundation
import KSwiftUICore
import HarmonyPluginWire

/// Starts a Harmony app. A plugin's `main.swift` is one line:
///
///     HarmonyPlugin.run(MyRootView())
///
/// In Wasm it connects the runtime to the host: the host calls the exported
/// `harmony_alloc` and `harmony_receive` with each Kten-encoded
/// `PluginInbound`, and the plugin answers through the imported
/// `harmony.send` with each `PluginOutbound`. `main` returns after this; the
/// host keeps the instance and calls its exports.
public enum HarmonyPlugin {
  @MainActor
  public static func run<Content: View>(_ content: Content) {
    let runtime = PluginRuntime(content)
    receiver = { data in
      MainActor.assumeIsolated {
        let message: PluginInbound
        do {
          message = try PluginCodec.decode(PluginInbound.self, from: data)
        } catch {
          log("A message from the host could not be decoded (\(data.count) bytes): \(error)")
          return
        }
        for reply in runtime.receive(message) { send(reply) }
      }
    }
  }

  nonisolated(unsafe) static var receiver: ((Data) -> Void)?

  /// Writes `text` to the host's log for this app.
  public static func log(_ text: String) { send(.log(text)) }

  static func send(_ message: PluginOutbound) {
    let data: Data
    do {
      data = try PluginCodec.encode(message)
    } catch {
      // The failure goes to the host's log, unless it was that very log line
      // that could not be encoded, which has nothing left to report through.
      if case .log = message { return }
      log("A message for the host could not be encoded: \(error)")
      return
    }
    #if os(WASI)
      data.withUnsafeBytes { bytes in
        guard let base = bytes.baseAddress else { return }
        hostSend(base, Int32(bytes.count))
      }
    #endif
  }
}

#if os(WASI)
  @_extern(wasm, module: "harmony", name: "send")
  private func hostSend(_ pointer: UnsafeRawPointer, _ count: Int32)

  /// Reserves `count` bytes for the host to write a message into; `harmony_receive` frees them.
  @_expose(wasm, "harmony_alloc")
  @_cdecl("harmony_alloc")
  public func harmonyAlloc(_ count: Int32) -> UnsafeMutableRawPointer {
    UnsafeMutableRawPointer.allocate(byteCount: max(Int(count), 1), alignment: 16)
  }

  /// Takes one message the host wrote at `pointer`.
  @_expose(wasm, "harmony_receive")
  @_cdecl("harmony_receive")
  public func harmonyReceive(_ pointer: UnsafeMutableRawPointer, _ count: Int32) {
    let data = Data(bytes: pointer, count: Int(count))
    pointer.deallocate()
    HarmonyPlugin.receiver?(data)
  }
#endif

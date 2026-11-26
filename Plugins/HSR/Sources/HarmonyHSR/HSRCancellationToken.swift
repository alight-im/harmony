#if os(macOS) || os(Linux)
import Foundation

/// Thread-safe cancellation shared by the tunnel task, WASM host callbacks and
/// any typed toolchain process started by HSR.
public final class HSRCancellationToken: @unchecked Sendable {
  private let lock = NSLock()
  private var cancelled = false

  public init() {}

  public var isCancelled: Bool {
    lock.lock()
    defer { lock.unlock() }
    return cancelled
  }

  public func cancel() {
    lock.lock()
    cancelled = true
    lock.unlock()
  }
}
#endif

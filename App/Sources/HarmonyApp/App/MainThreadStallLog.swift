import Logging

#if DEBUG
  /// Logs when the main actor is too busy to answer: a debug build's view of
  /// the stalls that freeze the interface, sent with its device logs.
  enum MainThreadStallLog {
    /// How often the main actor is asked.
    static let interval: Duration = .milliseconds(250)
    /// A wait at least this long is logged.
    static let threshold: Duration = .milliseconds(200)

    private static let logger = Logger(label: "harmony.main-thread")

    /// Asks the main actor every ``interval`` until cancelled.
    @concurrent static func watch() async {
      let clock = ContinuousClock()
      while true {
        do { try await Task.sleep(for: interval) } catch { return }
        let asked = clock.now
        await MainActor.run {}
        let waited = clock.now - asked
        if waited >= threshold {
          let ms = waited.components.seconds * 1000 + waited.components.attoseconds / 1_000_000_000_000_000
          logger.info("main thread stalled", metadata: ["ms": "\(ms)"])
        }
      }
    }
  }
#endif

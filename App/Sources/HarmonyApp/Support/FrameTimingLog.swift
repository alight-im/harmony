#if os(iOS) && DEBUG
  import Logging
  import QuartzCore
  import UIKit

  /// Debug-only timing of an animation: from ``begin(_:)`` it watches every
  /// screen refresh for a short window and then logs one line with each slow
  /// frame and each marked event, timed from the start. It exists to find
  /// what stalls the main thread while the composer opens or the sidebar
  /// closes.
  @MainActor
  final class FrameTimingLog: NSObject {
    static let shared = FrameTimingLog()

    private let logger = Logger(label: "harmony.frame-timing")
    private var label = ""
    /// How long after focus the refreshes are watched.
    private static let window: CFTimeInterval = 0.8
    /// A frame counts as slow past this many expected frame lengths.
    private static let slowFactor = 1.5

    private var link: CADisplayLink?
    private var start: CFTimeInterval = 0
    private var last: CFTimeInterval = 0
    private var entries: [String] = []
    private var frames = 0

    /// Starts a window named `label`.
    func begin(_ label: String) {
      self.label = label
      link?.invalidate()
      start = CACurrentMediaTime()
      last = start
      entries = []
      frames = 0
      let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
      link.add(to: .main, forMode: .common)
      self.link = link
    }

    /// Records an event in the running window.
    func mark(_ event: String) {
      guard link != nil else { return }
      entries.append("\(event)@\(Self.ms(CACurrentMediaTime() - start))")
    }

    @objc private func tick(_ link: CADisplayLink) {
      let now = link.timestamp
      let expected = link.targetTimestamp - link.timestamp
      let gap = now - last
      if frames > 0, expected > 0, gap > expected * Self.slowFactor {
        entries.append("slow \(Self.ms(gap))ms@\(Self.ms(now - start))")
      }
      frames += 1
      last = now
      if now - start > Self.window { finish() }
    }

    private func finish() {
      link?.invalidate()
      link = nil
      logger.info(
        "\(label) frames",
        metadata: ["frames": "\(frames)", "events": "\(entries.joined(separator: " "))"])
    }

    private static func ms(_ seconds: CFTimeInterval) -> Int { Int((seconds * 1000).rounded()) }
  }
#endif

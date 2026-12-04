#if os(iOS) && DEBUG
  import Logging
  #if !KIOS
    import Darwin
  #endif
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
    private var measurements: [String: (count: Int, duration: CFTimeInterval)] = [:]

    /// Starts a window named `label`.
    func begin(_ label: String) {
      self.label = label
      link?.invalidate()
      start = CACurrentMediaTime()
      last = start
      entries = []
      frames = 0
      measurements = [:]
      let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
      link.add(to: .main, forMode: .common)
      self.link = link
    }

    /// Records an event in the running window.
    func mark(_ event: String) {
      guard link != nil else { return }
      entries.append("\(event)@\(Self.ms(CACurrentMediaTime() - start))")
    }

    /// Times an operation only while a frame-timing window is active.
    /// Nested timings overlap; they are not additive.
    func measure<T>(_ name: String, _ operation: () -> T) -> T {
      guard link != nil else { return operation() }
      let began = CACurrentMediaTime()
      let result = operation()
      let elapsed = CACurrentMediaTime() - began
      let previous = measurements[name] ?? (count: 0, duration: 0)
      measurements[name] = (previous.count + 1, previous.duration + elapsed)
      if elapsed >= 0.008 {
        entries.append("\(name) \(Self.ms(elapsed))ms@\(Self.ms(began - start))")
      }
      return result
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

    /// Sample the app once per interaction, never on a display tick.
    private var footprint: String {
      #if !KIOS
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.stride)
        let slots = Int(count)
        let status = withUnsafeMutablePointer(to: &info) { pointer in
          pointer.withMemoryRebound(to: integer_t.self, capacity: slots) {
            task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
          }
        }
        if status == KERN_SUCCESS { return String(info.phys_footprint) }
      #endif
      return "unavailable"
    }

    func memoryWarning() {
      logger.warning("Device memory pressure", metadata: ["footprintBytes": "\(footprint)"])
    }

    private func finish() {
      link?.invalidate()
      link = nil
      let totals = measurements.keys.sorted().compactMap { name in
        measurements[name].map { "\(name):\($0.count)/\(Self.ms($0.duration))ms" }
      }.joined(separator: " ")
      logger.info(
        "\(label) frames",
        metadata: [
          "frames": "\(frames)",
          "footprintBytes": "\(footprint)",
          "events": "\(entries.joined(separator: " "))",
          "measurements": "\(totals)",
        ])
    }

    private static func ms(_ seconds: CFTimeInterval) -> Int { Int((seconds * 1000).rounded()) }
  }
#endif

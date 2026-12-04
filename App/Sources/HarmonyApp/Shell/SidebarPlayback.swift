import SwiftUI
#if os(iOS)
  import UIKit
#endif

/// Only the visual modifiers and backdrop observe the presentation frame.
/// Scroll ownership changes at the boundaries, not on every finger update.
@MainActor
@Observable
final class SidebarPlayback: NSObject {
  @ObservationIgnored private(set) var motion = SidebarMotion()
  private(set) var interaction = SidebarMotion.Interaction.page
  private(set) var frame = SidebarMotion().frame()
  @ObservationIgnored private var presentedAt = ContinuousClock.now
  #if os(iOS)
    @ObservationIgnored private var link: CADisplayLink?
  #endif

  func reset(open: Bool) {
    motion = SidebarMotion(open: open)
    update()
  }

  func beginScrubbing() {
    motion.beginScrubbing(at: motion.running ? presentedAt : .now)
    update()
  }

  func scrub(to progress: Double) {
    motion.scrub(to: progress)
    update()
  }

  func animate(open: Bool, releaseVelocity: Double?) {
    motion.animate(open: open, releaseVelocity: releaseVelocity, at: max(.now, presentedAt))
    update()
  }

  private func update() {
    if interaction != motion.interaction { interaction = motion.interaction }
    presentedAt = max(.now, presentedAt)
    frame = motion.frame(at: presentedAt)
    #if os(iOS)
      guard motion.remaining(at: presentedAt) > .zero else {
        stop()
        return
      }
      guard link == nil else { return }
      let display = CADisplayLink(target: self, selector: #selector(tick(_:)))
      display.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
      display.add(to: .main, forMode: .common)
      link = display
    #endif
  }

  #if os(iOS)
    /// Sample for the refresh that will show this frame, not the varying
    /// time at which the main run loop happens to call us.
    @objc private func tick(_ display: CADisplayLink) {
      let lead = max(0, display.targetTimestamp - CACurrentMediaTime())
      presentedAt = max(presentedAt, ContinuousClock.now.advanced(by: .seconds(lead)))
      frame = motion.frame(at: presentedAt)
      if motion.remaining(at: presentedAt) == .zero { stop() }
    }
  #endif

  func stop() {
    #if os(iOS)
      link?.invalidate()
      link = nil
    #endif
  }
}

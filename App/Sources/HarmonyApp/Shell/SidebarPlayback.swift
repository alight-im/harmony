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
  private(set) var isPlaying = false
  private(set) var acceptsSidebarTouches = false
  @ObservationIgnored private var opening = false
  @ObservationIgnored private var clock = SidebarDisplayClock()
  var progress: Double { motion.progress(at: clock.now) }
  #if os(iOS)
    @ObservationIgnored private var link: CADisplayLink?
  #endif

  func reset(open: Bool) {
    opening = open
    motion = SidebarMotion(open: open)
    update()
  }

  func beginScrubbing() {
    opening = false
    motion.beginScrubbing(at: clock.now)
    update()
  }

  func scrub(to progress: Double) {
    motion.scrub(to: progress)
    update()
  }

  func animate(open: Bool, releaseVelocity: Double?) {
    opening = open
    motion.animate(open: open, releaseVelocity: releaseVelocity, at: clock.now)
    update()
  }

  private func present() {
    frame = motion.frame(at: clock.now)
    // The last few points coast for much longer than a tap. Activate the
    // controls as soon as the rows are readable and near their resting place.
    let ready = opening && frame.isReadable
    if acceptsSidebarTouches != ready { acceptsSidebarTouches = ready }
  }

  private func update() {
    if interaction != motion.interaction { interaction = motion.interaction }
    present()
    #if os(iOS)
      guard motion.remaining(at: clock.now) > .zero else {
        stop()
        return
      }
      guard link == nil else { return }
      let display = CADisplayLink(target: self, selector: #selector(tick(_:)))
      display.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
      display.add(to: .main, forMode: .common)
      link = display
      isPlaying = true
    #endif
  }

  #if os(iOS)
    /// Sample for the refresh that will show this frame, not the varying
    /// time at which the main run loop happens to call us.
    @objc private func tick(_ display: CADisplayLink) {
      clock.step(timestamp: display.timestamp, target: display.targetTimestamp)
      present()
      if motion.remaining(at: clock.now) == .zero { stop() }
    }
  #endif

  func stop() {
    #if os(iOS)
      link?.invalidate()
      link = nil
      clock.stop()
      if isPlaying { isPlaying = false }
    #endif
  }
}

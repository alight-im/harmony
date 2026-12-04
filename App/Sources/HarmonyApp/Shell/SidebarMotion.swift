import Foundation

/// The elapsed time shown by the display. Setup and skipped callbacks must
/// not consume the opening glide before the first frame reaches the screen.
struct SidebarDisplayClock {
  private(set) var now = ContinuousClock.now
  private var lastTarget: Double?

  mutating func step(timestamp: Double, target: Double) {
    let elapsed = target - (lastTarget ?? timestamp)
    lastTarget = target
    // Allow ordinary frame-rate changes without jumping past the reveal
    // after a busy layout or a suspended scene.
    now = now.advanced(by: .seconds(min(1.0 / 30, max(0, elapsed))))
  }

  mutating func stop() { lastTarget = nil }
}

/// A single clock for the list, fixed controls and two backdrop regions.
/// Scrubbing or reversing a running transition keeps the same path until it settles.
struct SidebarMotion {
  /// A drag owns the touch even when the finger has reached an endpoint.
  enum Interaction { case page, sidebar, locked }

  private(set) var interaction: Interaction

  struct Frame {
    let milliseconds: Double
    let offset: CGFloat
    let list: Double
    let newChat: Double
    let controls: Double
    let leadingBlur: Double
    let trailingBlur: Double
    let pageScale: Double
    let transmission: Double
    let snapshotOpacity: Double

    /// The scroll view owns its edge effects even when all its children are invisible.
    var foregroundOpacity: Double { max(list, newChat, controls) }
    var isReadable: Bool { list >= 0.8 && abs(offset) < 22 }

    func relativeOpacity(_ opacity: Double) -> Double {
      foregroundOpacity > 0 ? opacity / foregroundOpacity : 0
    }

    init(_ time: Double, _ x: CGFloat, _ list: Double, _ newChat: Double, _ controls: Double,
         _ leadingBlur: Double, _ trailingBlur: Double, _ pageScale: Double, _ transmission: Double,
         snapshotOpacity: Double? = nil) {
      milliseconds = time
      offset = x
      self.list = list
      self.newChat = newChat
      self.controls = controls
      self.leadingBlur = leadingBlur
      self.trailingBlur = trailingBlur
      self.pageScale = pageScale
      self.transmission = transmission
      // Keep the live Retina page visible through the first few points of blur.
      self.snapshotOpacity = snapshotOpacity ?? Self.handoff(leadingBlur)
    }

    private static func handoff(_ spread: Double) -> Double {
      let t = min(1, max(0, spread * 56 / 5))
      return t * t * (3 - 2 * t)
    }

    /// A normal drag follows the finger. A coalesced flick may cross the
    /// entire travel between display ticks, so bound each layer by the
    /// presentation it could have reached since the gesture began.
    func limited(by limit: Frame, opening: Bool) -> Frame {
      func bound(_ value: Double, _ threshold: Double) -> Double {
        opening ? min(value, threshold) : max(value, threshold)
      }
      func inverseBound(_ value: Double, _ threshold: Double) -> Double {
        opening ? max(value, threshold) : min(value, threshold)
      }
      // Bound the list too. A flick can otherwise put the rows at their
      // final margin while the text is still transparent.
      return Frame(milliseconds, bound(offset, limit.offset), bound(list, limit.list),
                   bound(newChat, limit.newChat), bound(controls, limit.controls),
                   bound(leadingBlur, limit.leadingBlur), bound(trailingBlur, limit.trailingBlur),
                   inverseBound(pageScale, limit.pageScale), inverseBound(transmission, limit.transmission),
                   snapshotOpacity: bound(snapshotOpacity, limit.snapshotOpacity))
    }

    /// Continue directly from the visible frame at lift. Restarting the
    /// tap fades here would leave the buttons still, then make them jump.
    func finishOpening(travel: Double, phase: Double, speed: Double) -> Frame {
      func remaining(_ decay: Double) -> Double {
        SidebarMotion.remainder(phase, decay: decay, speed: speed)
      }
      let leading = remaining(3.6)
      let trailing = remaining(3.3)
      return Frame(
        milliseconds, offset * (1 - travel),
        1 - (1 - list) * remaining(3.1),
        1 - (1 - newChat) * remaining(4.2),
        1 - (1 - controls) * remaining(3.7),
        1 - (1 - leadingBlur) * leading, 1 - (1 - trailingBlur) * trailing,
        0.951 + (pageScale - 0.951) * trailing, 0.64 + (transmission - 0.64) * leading,
        snapshotOpacity: 1 - (1 - snapshotOpacity) * remaining(9)
      )
    }

    /// The list follows the pan's momentum. The other layers can finish on
    /// their own curves, each starting at its actual value at lift-off.
    func blended(to end: Frame, by t: Double, layers: Frame? = nil) -> Frame {
      func mix(_ a: Double, _ b: Double, _ amount: Double? = nil) -> Double {
        a + (b - a) * (amount ?? t)
      }
      func amount(_ value: Double) -> Double { end.list == 1 ? value : 1 - value }
      let blur = layers.map { amount($0.leadingBlur) } ?? t
      let leading = mix(leadingBlur, end.leadingBlur, blur)
      // Catch a closing tap without blending sharp text through the whole swipe.
      let correction = snapshotOpacity - Self.handoff(leadingBlur)
      return Frame(mix(milliseconds, end.milliseconds), mix(offset, end.offset),
                   mix(list, end.list, layers.map { amount($0.list) }),
                   mix(newChat, end.newChat, layers.map { amount($0.newChat) }),
                   mix(controls, end.controls, layers.map { amount($0.controls) }),
                   leading, mix(trailingBlur, end.trailingBlur, layers.map { amount($0.trailingBlur) }),
                   mix(pageScale, end.pageScale, layers.map { amount((1 - $0.pageScale) / 0.049) }),
                   mix(transmission, end.transmission, layers.map { amount((1 - $0.transmission) / 0.36) }),
                   snapshotOpacity: min(1, Self.handoff(leading) + correction * (1 - blur)))
    }
  }

  static let openDuration = 540.0
  static let closeDuration = 290.0

  private var openingPath = true
  private var position = 0.0
  private var destination = 0.0
  private var start: ContinuousClock.Instant?
  private var swipeStart: ContinuousClock.Instant?
  private var releaseVelocity: Double?
  private var interactive = false
  /// A pan and a tap traverse the same opening track. The finger can slow
  /// the track down. On release the play rate eases back to normal.
  private var glide: Glide?

  private struct Glide {
    let milliseconds: Double
    let rate: Double

    // Blend velocity to one over a short portion of the remaining glide.
    // Integrating that velocity keeps displacement continuous at lift.
    var ramp: Double { min(85, (openDuration - milliseconds) / 2) }
    var duration: Double { openDuration - milliseconds + (1 - rate) * ramp / 2 }

    func time(after elapsed: Double) -> Double {
      guard elapsed < duration, ramp > 0 else { return openDuration }
      let t = min(1, max(0, elapsed / ramp))
      return milliseconds + elapsed + (rate - 1) * ramp * t * (1 - t / 2)
    }
  }

  /// Reserve the end of the drag for the slow tail of the spring.
  private static func scrubTime(_ p: Double) -> Double {
    openDuration * p / (3 - 2 * p)
  }

  private var anchor: (progress: Double, frame: Frame)?

  init(open: Bool = false) {
    interaction = open ? .sidebar : .page
    position = open ? 1 : 0
    destination = position
  }

  var running: Bool { start != nil || swipeStart != nil }
  private var duration: Double { openingPath ? Self.openDuration : Self.closeDuration }
  private var distance: Double { abs(destination - position) }

  /// A tap follows the recording. A released pan snaps through the rest of
  /// the path, with a shorter response for a flick or a small correction.
  private var settleMilliseconds: Double {
    if let glide { return glide.duration }
    guard let releaseVelocity else { return distance * duration }
    let rate = 1 + min(0.45, releaseVelocity / 16)
    guard destination == 1, let anchor else { return (85 + 130 * sqrt(distance)) / rate }
    let travel = (105 + 175 * cbrt(distance)) / rate
    // A full-width flick may still have a few frames of reveal left.
    return max(travel, 165 * sqrt(1 - anchor.frame.list))
  }

  /// The remaining path, measured from the release rather than from the next layout.
  func remaining(at now: ContinuousClock.Instant = .now) -> Duration {
    let settled = start?.advanced(by: .milliseconds(settleMilliseconds)) ?? now
    let end = max(settled, swipeStart?.advanced(by: .milliseconds(duration)) ?? settled)
    return max(.zero, now.duration(to: end))
  }

  func progress(at now: ContinuousClock.Instant = .now) -> Double {
    guard let start, now > start else { return position }
    let elapsed = start.duration(to: now).components
    let ms = Double(elapsed.seconds) * 1000 + Double(elapsed.attoseconds) / 1e15
    guard distance > 0, ms < settleMilliseconds else { return destination }
    if let glide { return glide.time(after: ms) / Self.openDuration }
    if let releaseVelocity {
      // Preserve the release slope, then coast to zero speed and acceleration.
      let speed = releaseVelocity * settleMilliseconds / (1000 * distance)
      let t = ms / settleMilliseconds
      let remaining = destination == 1
        ? Self.openingSpring(t, speed: speed)
        : Self.remainder(t, decay: 6, speed: min(6, speed))
      return position + (destination - position) * (1 - remaining)
    }
    return destination == 1 ? min(1, position + ms / duration) : max(0, position - ms / duration)
  }

  mutating func pause(at now: ContinuousClock.Instant = .now) {
    interaction = .locked
    position = progress(at: now)
    start = nil
    glide = nil
    swipeStart = nil
    releaseVelocity = nil
    if position == 0 || position == 1 { openingPath = position == 0 }
  }

  mutating func scrub(to progress: Double) {
    interaction = .locked
    interactive = true
    position = min(1, max(0, progress))
  }

  /// Catch an in-flight animation at its presentation position, not its clock time.
  mutating func beginScrubbing(at now: ContinuousClock.Instant = .now) {
    let current = frame(at: now)
    let fromRest = interaction != .locked
    pause(at: now)
    if !fromRest && (current.foregroundOpacity > 0 || current.snapshotOpacity > 0) {
      position = min(0.999, max(0.001, 1 + current.offset / Self.dragTravel))
      anchor = (position, current)
    } else {
      anchor = nil
    }
    if fromRest { swipeStart = now }
    interactive = true
  }

  static let dragTravel = 180.0

  /// Critically damped glide shared by taps and the leading edge of a flick.
  /// Only taper the subpoint tail, so the final frame reaches rest exactly.
  private static func openingOffset(milliseconds: Double) -> Double {
    let rate = 18.915 / 1000
    let join = 380.0
    let phase = rate * min(milliseconds, join)
    let offset = -149.13 * (1 + phase) * exp(-phase)
    guard milliseconds > join else { return offset }
    // Match position and velocity at the join and coast monotonically to
    // rest. Fading the residual separately creates a second speed peak.
    let slope = rate * phase / (1 + phase)
    let tail = openDuration - join
    return offset * pow(max(0, (openDuration - milliseconds) / tail), slope * tail)
  }

  /// The fixed buttons remain visible through a half swipe, then fade near the closed edge.
  private func dragFrame(_ p: Double, layers: Frame? = nil) -> Frame {
    if let anchor {
      if p == anchor.progress { return anchor.frame }
      let open = p > anchor.progress
      let fraction = open ? (p - anchor.progress) / (1 - anchor.progress) : 1 - p / anchor.progress
      let endpoint = open ? Self.sample(opening: true, milliseconds: Self.openDuration)
        : Frame(0, -Self.dragTravel, 0, 0, 0, 0, 0, 1, 1)
      return anchor.frame.blended(to: endpoint, by: fraction, layers: layers)
    }
    if openingPath { return Self.sample(opening: true, milliseconds: Self.scrubTime(p)) }
    func reveal(_ range: ClosedRange<Double>) -> Double {
      let t = min(1, max(0, (p - range.lowerBound) / (range.upperBound - range.lowerBound)))
      return t * t * (3 - 2 * t)
    }
    let list = reveal(0.16...1)
    let newChat = reveal(0.22...0.55)
    let controls = reveal(0.16...0.51)
    // A pan begins several points into the touch. Ease the backdrop in from
    // zero velocity independently of the list's horizontal path.
    let spread = p * p * (2 - p)
    return Frame(0, (p - 1) * Self.dragTravel, list, newChat, controls,
                 spread * (1.3 - 0.3 * spread), spread, 1 - 0.049 * spread, 1 - 0.36 * spread)
  }

  mutating func animate(open: Bool, releaseVelocity: Double? = nil, at now: ContinuousClock.Instant = .now) {
    if open, openingPath, let began = swipeStart, start == nil, anchor == nil {
      let elapsed = max(0, began.duration(to: now) / .milliseconds(1))
      let requested = Self.scrubTime(position)
      let visible = min(elapsed, requested)
      let denominator = 3 - 2 * position
      let speed = (releaseVelocity ?? 0) * Self.openDuration * 0.003 / (denominator * denominator)
      glide = Glide(milliseconds: visible, rate: requested >= elapsed ? 1 : min(1.35, max(0, speed)))
      position = visible / Self.openDuration
      destination = 1
      swipeStart = nil
      interactive = false
      start = now
      return
    }
    let continuing = !open && !openingPath && start == nil && remaining(at: now) > .zero ? swipeStart : nil
    let current = continuing == nil ? frame(at: now) : dragFrame(position)
    let reversing = start != nil && (destination == 1) != open
    pause(at: now)
    if reversing { interactive = true }
    if let continuing {
      openingPath = open
      swipeStart = continuing
    }
    if interactive {
      if continuing == nil, (releaseVelocity != nil || reversing), current.foregroundOpacity > 0, current.offset != 0 {
        position = min(0.999, max(0.001, 1 + current.offset / Self.dragTravel))
      }
      anchor = (position, current)
    }
    destination = open ? 1 : 0
    let velocity = releaseVelocity ?? (reversing ? 0 : nil)
    self.releaseVelocity = velocity.map { max(0, open ? $0 : -$0) }
    let revealing = open && interactive && releaseVelocity != nil && current.list < 1
    if position != destination || swipeStart != nil || revealing {
      start = now
    } else {
      interaction = open ? .sidebar : .page
    }
  }

  func frame(at now: ContinuousClock.Instant = .now) -> Frame {
    if let glide, let start {
      return Self.sample(opening: true, milliseconds: glide.time(after: max(0, start.duration(to: now) / .milliseconds(1))))
    }
    if let swipeStart, openingPath, anchor == nil {
      let elapsed = max(0, swipeStart.duration(to: now) / .milliseconds(1))
      return Self.sample(opening: true, milliseconds: min(Self.scrubTime(position), elapsed))
    }
    let progress = progress(at: now)
    if interactive {
      var released: Frame?
      var layers: Frame?
      if let start, let releaseVelocity, now > start {
        let phase = min(1, start.duration(to: now) / .milliseconds(settleMilliseconds))
        if destination == 1, let anchor {
          let travel = distance > 0 ? (progress - position) / distance : 0
          released = anchor.frame.finishOpening(travel: travel, phase: phase, speed: min(1.4, releaseVelocity / 4))
        } else if progress != destination {
          let time = phase * (0.4 + 0.6 * phase) * Self.closeDuration
          layers = Self.sample(opening: false, milliseconds: time)
        }
      }
      let frame = released ?? dragFrame(progress, layers: layers)
      guard let swipeStart else { return frame }
      let time = swipeStart.duration(to: now) / .milliseconds(1)
      guard time < duration else { return frame }
      let limit = Self.sample(opening: openingPath, milliseconds: time, swiping: true)
      return frame.limited(by: limit, opening: openingPath)
    }
    let elapsed = openingPath ? progress : 1 - progress
    return Self.sample(opening: openingPath, milliseconds: elapsed * duration)
  }

  /// Critically damped displacement, starting at the pan velocity. Limit
  /// the slope to avoid overshoot on short releases. Taper the exponential
  /// tail to rest before scrolling unlocks, preserving the initial slope.
  private static func openingSpring(_ phase: Double, speed: Double) -> Double {
    let frequency = 4.7
    let displacement = 1 + max(0, frequency - speed) * phase
    let taper = 1 - phase * phase * phase
    return displacement * exp(-frequency * phase) * pow(taper, 4)
  }

  /// A finite ease with a single speed peak. The quadratic cancels the first
  /// two derivatives of the decay at rest, or carries the incoming pan speed.
  private static func remainder(_ t: Double, decay: Double, speed: Double = 0) -> Double {
    let curvature = max(0, decay * ((decay + 1) / 2 - speed))
    return pow(1 - t, decay) * (1 + (decay - speed) * t + curvature * t * t)
  }

  /// The list coasts to its margin after the buttons finish appearing.
  static func sample(opening: Bool, milliseconds: Double, swiping: Bool = false) -> Frame {
    let duration = opening ? openDuration : closeDuration
    let time = min(duration, max(0, milliseconds))
    func coast(_ decay: Double, from start: Double = 0, until end: Double? = nil) -> Double {
      let t = min(1, max(0, (time - start) / ((end ?? duration) - start)))
      return remainder(t, decay: decay)
    }
    // A tap starts at rest. A flick is already moving when the recognizer
    // takes ownership. Both converge on the same long deceleration.
    let phase = time / duration
    if opening {
      // The page softens from the leading edge before the text appears.
      let scale = pow(1 - phase, 2.6)
      let leading = 1 - pow(1 - phase, 3.8)
      let trailing = 1 - pow(1 - phase, 2.2)
      return Frame(
        time, openingOffset(milliseconds: time),
        1 - coast(11.9, from: 10),
        1 - coast(8.5, from: 20, until: duration * 0.60),
        1 - coast(10, from: 19, until: duration * 0.73),
        leading, trailing, 0.951 + 0.049 * scale, 0.64 + 0.36 * coast(9.2, from: 15)
      )
    }
    let travel = swiping
      ? remainder(phase, decay: 7, speed: 3.6)
      : (1 + 8 * phase) * pow(1 - phase, 8)
    return Frame(
      time, -150 * (1 - travel),
      coast(8.8), coast(7), coast(6.8, until: 220),
      pow(1 - phase, 3.1), pow(1 - phase, 6.6),
      1 - 0.049 * pow(1 - phase, 2.65) * coast(3, from: 104, until: 205),
      1 - 0.36 * coast(7),
      snapshotOpacity: coast(4, from: 125, until: 228)
    )
  }
}

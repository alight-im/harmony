import CoreGraphics
import Foundation
import Testing

@testable import HarmonyApp

@Suite struct ShellInteractionPolicyTests {
  @Test func sidebarOwnsScrollingOnlyAtRest() {
    let start = ContinuousClock.now
    for open in [true, false] {
      var motion = SidebarMotion(open: open)
      #expect(motion.interaction == (open ? .sidebar : .page))
      motion.pause()
      #expect(motion.interaction == .locked)
      motion.scrub(to: open ? 0 : 1)
      #expect(motion.interaction == .locked)
      motion.scrub(to: 0.5)
      motion.animate(open: !open, at: start)
      #expect(motion.interaction == .locked)
      let duration: Duration = .milliseconds((open ? SidebarMotion.closeDuration : SidebarMotion.openDuration) / 2)
      #expect(motion.remaining(at: start) == duration)
      #expect(motion.remaining(at: start.advanced(by: duration)) == .zero)
      #expect(motion.progress(at: start.advanced(by: duration)) == (open ? 0 : 1))

      motion.pause()
      motion.scrub(to: open ? 1 : 0)
      motion.animate(open: open)
      #expect(motion.interaction == (open ? .sidebar : .page))
      #expect(!motion.running)
    }
  }

  @Test func sidebarSeparatesListControlsAndBackdrop() {
    for opening in [true, false] {
      var previous = SidebarMotion.sample(opening: opening, milliseconds: 0)
      let duration = opening ? SidebarMotion.openDuration : SidebarMotion.closeDuration
      for ms in 1...Int(duration.rounded(.up)) {
        let frame = SidebarMotion.sample(opening: opening, milliseconds: Double(ms))
        let (a, b) = opening ? (previous, frame) : (frame, previous)
        #expect(a.offset <= b.offset && a.list <= b.list)
        #expect(a.controls <= b.controls && a.newChat <= b.newChat)
        #expect(a.leadingBlur <= b.leadingBlur && a.trailingBlur <= b.trailingBlur)
        #expect(a.snapshotOpacity <= b.snapshotOpacity)
        #expect(a.pageScale >= b.pageScale && a.transmission >= b.transmission)
        for opacity in [frame.list, frame.newChat, frame.controls] {
          #expect(abs(frame.foregroundOpacity * frame.relativeOpacity(opacity) - opacity) < 1e-12)
        }
        previous = frame
      }
      // One acceleration and one coast, even across the recording's dropped frames.
      for hz in [60, 120] {
        var last = SidebarMotion.sample(opening: opening, milliseconds: 0)
        var previousStep = 0.0
        var slowing = false
        for tick in 1...Int((duration * Double(hz) / 1000).rounded(.up)) {
          let time = Double(tick) * 1000 / Double(hz)
          let frame = SidebarMotion.sample(opening: opening, milliseconds: time)
          let step = abs(frame.offset - last.offset)
          let seconds = 1 / Double(hz)
          #expect(abs(step - previousStep) < (opening ? 51_000 : 130_000) * seconds * seconds)
          #expect(abs(frame.controls - last.controls) < 15 * seconds)
          #expect(abs(frame.newChat - last.newChat) < 17 * seconds)
          #expect(abs(frame.leadingBlur - last.leadingBlur) < 11 * seconds)
          if step < previousStep { slowing = true }
          if slowing { #expect(step <= previousStep) }
          #expect(step * Double(hz) < (opening ? 1_200 : 1_850))
          previousStep = step
          last = frame
        }
        #expect(slowing)
      }
    }
    // Blur leads the text, and the buttons arrive before the list comes to rest.
    let entering = SidebarMotion.sample(opening: true, milliseconds: SidebarMotion.openDuration / 4)
    #expect(entering.offset < 0 && entering.leadingBlur > entering.trailingBlur)
    #expect(entering.list > 0 && entering.controls > entering.list)
    let opened = SidebarMotion.sample(opening: true, milliseconds: SidebarMotion.openDuration)
    #expect(opened.offset == 0 && opened.list == 1 && opened.controls == 1)
    let exiting = SidebarMotion.sample(opening: false, milliseconds: SidebarMotion.closeDuration / 3)
    #expect(exiting.offset < opened.offset && exiting.newChat > exiting.list && exiting.list > exiting.controls)
    #expect(exiting.leadingBlur > exiting.trailingBlur)
    let closed = SidebarMotion.sample(opening: false, milliseconds: SidebarMotion.closeDuration)
    #expect(closed.leadingBlur == 0 && closed.trailingBlur == 0)
  }

  @Test func openingCurvesThroughTheVisibleGlide() {
    let start = ContinuousClock.now
    var tap = SidebarMotion()
    tap.animate(open: true, at: start)
    var flick = SidebarMotion()
    flick.beginScrubbing(at: start)
    flick.scrub(to: 1)
    let lift = start.advanced(by: .milliseconds(50))
    let visible = flick.frame(at: lift)
    flick.animate(open: true, releaseVelocity: 6, at: lift)
    #expect(flick.frame(at: lift).offset == visible.offset)
    // A flick that crosses the drawer before the first legible frame
    // must follow the same glide as a tap, including after lift.
    var last = visible
    var steps = [Double]()
    for tick in 2...7 {
      let time = start.advanced(by: .milliseconds(50 * tick))
      let next = flick.frame(at: time)
      #expect(abs(next.offset - tap.frame(at: time).offset) < 0.001)
      steps.append(next.offset - last.offset)
      last = next
    }
    #expect(steps.allSatisfy { $0 > 0 })
    #expect(zip(steps, steps.dropFirst()).allSatisfy { $0 > $1 })
    #expect(last.list > 0 && last.offset < 0)
    #expect(flick.frame(at: start.advanced(by: .seconds(1))).offset == 0)
  }

  @Test func dragAndLiftShareTheDisplayedCurve() {
    var clock = SidebarDisplayClock()
    let start = clock.now
    var pan = SidebarMotion()
    pan.beginScrubbing(at: start)
    pan.scrub(to: 1)
    clock.step(timestamp: 12, target: 12 + 1.0 / 60)
    let first = pan.frame(at: clock.now)
    #expect(first.leadingBlur > first.list && !first.isReadable)
    clock.step(timestamp: 13, target: 13 + 1.0 / 60)
    let afterStall = pan.frame(at: clock.now)
    #expect(afterStall.offset > first.offset && !afterStall.isReadable)
    let held = start.advanced(by: .seconds(1))
    func offset(_ p: Double) -> Double {
      pan.scrub(to: p)
      return pan.frame(at: held).offset
    }
    let offsets = (0...8).map { offset(Double($0) / 8) }
    let steps = zip(offsets, offsets.dropFirst()).map { $1 - $0 }
    #expect(steps.allSatisfy { $0 > 0 })
    #expect(steps[2] > steps[0] && steps[5] > steps[6] && steps[6] > steps[7])
    let before = offset(0.5 - 0.0001)
    let lift = offset(0.5)
    #expect(lift == offsets[4])
    pan.animate(open: true, releaseVelocity: 1, at: held)
    let after = pan.frame(at: held.advanced(by: .microseconds(100))).offset
    #expect(Double(pan.frame(at: held).offset) == lift)
    #expect(abs((after - lift) - (lift - before)) < 0.0001)
  }

  @Test func selectingARowWhileOpeningClosesFromThatFrame() {
    let start = ContinuousClock.now
    var motion = SidebarMotion()
    motion.animate(open: true, at: start)
    let tap = start.advanced(by: .milliseconds(210))
    let visible = motion.frame(at: tap)
    #expect(visible.isReadable && visible.offset < 0)
    motion.animate(open: false, at: tap)
    #expect(motion.frame(at: tap).offset == visible.offset)
    #expect(motion.frame(at: tap).list == visible.list)
    let finished = motion.frame(at: tap.advanced(by: motion.remaining(at: tap)))
    #expect(finished.foregroundOpacity == 0 && finished.snapshotOpacity == 0)
  }

  @Test func cancellingASwipeRetainsItsPresentationFrame() {
    for open in [true, false] {
      var motion = SidebarMotion(open: open)
      motion.pause()
      motion.scrub(to: open ? 0.8 : 0.4)
      let current = motion.frame()
      let before = ContinuousClock.now
      motion.animate(open: open, releaseVelocity: 0)
      let first = motion.frame(at: before)
      #expect(first.offset == current.offset && first.list == current.list)
      #expect(first.controls == current.controls && first.leadingBlur == current.leadingBlur)
      #expect(motion.progress(at: before.advanced(by: .seconds(1))) == (open ? 1 : 0))
    }
  }

  @Test func briefFlicksSettleByVelocityWithoutReplayingTheTap() {
    let start = ContinuousClock.now
    let controller = SidebarGestureController(geometry: SidebarGeometry(width: 428, maxCornerRadius: 55))
    var fast = SidebarMotion()
    fast.beginScrubbing(at: start)
    fast.scrub(to: 149 / controller.travel)
    let lift = start.advanced(by: .milliseconds(33))
    let early = fast.frame(at: lift)
    #expect(early.offset < 149 - controller.travel)
    #expect(early.list > 0 && early.list < 0.08)
    fast.scrub(to: 1)
    let full = fast.frame(at: lift)
    fast.animate(open: true, releaseVelocity: 6, at: lift)
    #expect(fast.interaction == .locked && fast.frame(at: lift).offset == full.offset && full.offset < 0)
    #expect(fast.frame(at: lift).list == full.list)
    #expect(fast.remaining(at: lift) > .zero && fast.remaining(at: lift) < .milliseconds(SidebarMotion.openDuration))
    let end = lift.advanced(by: fast.remaining(at: lift))
    #expect(fast.frame(at: end).list == 1 && fast.frame(at: end).offset == 0)

    // A partial swipe must continue immediately without a second tap fade
    // or a sudden change in speed when the release overtakes the drag.
    for hz in [60, 120] {
      var partial = SidebarMotion()
      partial.beginScrubbing(at: start)
      partial.scrub(to: 56 / controller.travel)
      let release = start.advanced(by: .milliseconds(66))
      var previous = partial.frame(at: release)
      partial.animate(open: true, releaseVelocity: 4, at: release)
      #expect(partial.frame(at: release).newChat == previous.newChat)
      #expect(partial.frame(at: release).offset == previous.offset)
      let span = partial.remaining(at: release) / .seconds(1)
      #expect(span > 0 && span * 1000 < SidebarMotion.openDuration)
      var lastSpeed = 4 * controller.travel
      var decelerating = false
      for tick in 1...(Int(span * Double(hz)) + 1) {
        let frame = partial.frame(at: release.advanced(by: .seconds(Double(tick) / Double(hz))))
        if tick == 1 {
          #expect(frame.list > previous.list && frame.newChat > previous.newChat)
        }
        let speed = (frame.offset - previous.offset) * Double(hz)
        #expect(speed >= 0 && speed < 1600)
        if speed < lastSpeed { decelerating = true }
        if decelerating { #expect(speed <= lastSpeed) }
        lastSpeed = speed
        #expect(frame.newChat >= previous.newChat && frame.newChat - previous.newChat < 13 / Double(hz))
        #expect(frame.list >= previous.list && frame.list - previous.list < 11 / Double(hz))
        previous = frame
      }
      #expect(previous.list == 1 && previous.offset == 0)
    }

    var closing = SidebarMotion(open: true)
    closing.beginScrubbing(at: start)
    closing.scrub(to: 0)
    closing.animate(open: false, releaseVelocity: -6, at: lift)
    let fading = closing.frame(at: start.advanced(by: .milliseconds(100)))
    #expect(abs(fading.newChat - 0.37) < 0.04 && abs(fading.controls - 0.16) < 0.03)
    #expect(abs(fading.offset + 134) < 5 && fading.list > 0.15)
    let caughtClose = start.advanced(by: .milliseconds(67))
    let visible = closing.frame(at: caughtClose)
    closing.beginScrubbing(at: caughtClose)
    #expect(closing.frame().offset == visible.offset && closing.frame().newChat == visible.newChat)
    for open in [true, false] {
      let sign: CGFloat = open ? 1 : -1
      let position = SidebarInteractionPolicy.progress(
        startProgress: open ? 0 : 1, translationWidth: sign * 18, openOffset: controller.travel)
      #expect(controller.shouldOpenSidebar(
        translationWidth: sign * 18, predictedEndTranslationWidth: sign * 66,
        currentProgress: position, startedOpen: !open) == open)
      var motion = SidebarMotion(open: !open)
      motion.beginScrubbing(at: start.advanced(by: .milliseconds(-500)))
      motion.scrub(to: 1 - 80 / SidebarMotion.dragTravel)
      let dragged = motion.frame(at: start)
      if open {
        #expect(dragged.offset > -80 && dragged.offset < 0)
        #expect(dragged.newChat > dragged.list && dragged.controls > dragged.list)
      } else {
        #expect(dragged.offset == -80)
        #expect(dragged.controls == 1 && dragged.newChat == 1)
      }
      motion.scrub(to: position)
      if open {
        let first = motion.frame(at: start)
        #expect(first.leadingBlur > first.trailingBlur && first.trailingBlur > first.list)
        #expect(first.snapshotOpacity > first.foregroundOpacity && !first.isReadable)
      } else {
        #expect(abs(motion.frame().offset + 18) < 5)
      }
      var slow = motion
      slow.animate(open: open, releaseVelocity: 0, at: start)
      motion.animate(open: open, releaseVelocity: sign * 4, at: start)
      #expect(motion.remaining(at: start) < slow.remaining(at: start))
      let initial = motion.progress(at: start.advanced(by: .microseconds(100)))
      if open { #expect(initial > motion.progress(at: start)) }
      else { #expect(abs((initial - position) * 10_000 - sign * 4) < 0.05) }
      let final = start.advanced(by: motion.remaining(at: start))
      let lastTick = motion.frame(at: final.advanced(by: .milliseconds(-8)))
      #expect(abs(lastTick.offset - motion.frame(at: final).offset) < 0.1)
      let halfway = start.advanced(by: motion.remaining(at: start) / 2)
      let middle = motion.progress(at: halfway)
      #expect(open ? middle > position && middle < 1 : middle < position && middle > 0)
      let coast = motion.frame(at: halfway)
      if open {
        #expect(coast.offset > motion.frame(at: start).offset && coast.offset < 0)
        #expect(coast.list > 0 && coast.list < 1)
        #expect(coast.newChat > coast.controls && coast.controls > coast.list)
        #expect(coast.leadingBlur > coast.trailingBlur && coast.isReadable)
      } else {
        #expect(coast.newChat > coast.list && coast.list > coast.controls && coast.controls > 0)
      }
      var previous = motion.frame(at: start)
      for tick in 1...32 {
        let frame = motion.frame(at: start.advanced(by: motion.remaining(at: start) * tick / 32))
        let (a, b) = open ? (previous, frame) : (frame, previous)
        #expect(a.offset <= b.offset && a.list <= b.list && a.controls <= b.controls)
        #expect(a.leadingBlur <= b.leadingBlur && a.trailingBlur <= b.trailingBlur)
        #expect(a.pageScale >= b.pageScale && a.transmission >= b.transmission)
        previous = frame
      }
      let end = motion.progress(at: final)
      #expect(end == (open ? 1 : 0))

      let caught = start.advanced(by: .milliseconds(38))
      let frame = motion.frame(at: caught)
      var interrupted = motion
      interrupted.beginScrubbing(at: caught)
      #expect(interrupted.frame().offset == frame.offset && interrupted.frame().controls == frame.controls)
      interrupted.scrub(to: interrupted.progress() - 0.01)
      #expect(abs(interrupted.frame().offset - frame.offset + SidebarMotion.dragTravel * 0.01) < 0.001)
      motion.animate(open: !open, releaseVelocity: -sign, at: caught)
      let reversed = motion.frame(at: caught)
      #expect(frame.offset == reversed.offset && frame.list == reversed.list)
      #expect(frame.leadingBlur == reversed.leadingBlur && frame.trailingBlur == reversed.trailingBlur)
      #expect(frame.snapshotOpacity == reversed.snapshotOpacity)
    }
  }

  @Test func shortcutBackRejectsPullDownAndRespectsReadingDirection() {
    for rtl in [true, false] {
      let forward: CGFloat = rtl ? -1 : 1
      func accepts(_ x: CGFloat, _ y: CGFloat) -> Bool {
        SidebarInteractionPolicy.isBackSwipe(velocity: CGSize(width: x * forward, height: y), rightToLeft: rtl)
      }
      #expect(accepts(180, 8))
      #expect(accepts(1200, -180))
      #expect(!accepts(100, 300))
      #expect(!accepts(-180, 5))
      #expect(!accepts(0, 0))
    }
  }

  @Test func openPanNeedsAClearlyHorizontalRightwardSwipe() {
    #expect(
      SidebarInteractionPolicy.shouldBeginOpenPan(
        isGestureEnabled: true, progress: 0, velocity: CGSize(width: 300, height: 20)))
    #expect(
      !SidebarInteractionPolicy.shouldBeginOpenPan(
        isGestureEnabled: true, progress: 0, velocity: CGSize(width: 100, height: 300)))
    #expect(
      !SidebarInteractionPolicy.shouldBeginOpenPan(
        isGestureEnabled: true, progress: 0, velocity: CGSize(width: -300, height: 0)))
    #expect(
      !SidebarInteractionPolicy.shouldBeginOpenPan(
        isGestureEnabled: false, progress: 0, velocity: CGSize(width: 300, height: 0)))
    #expect(
      !SidebarInteractionPolicy.shouldBeginOpenPan(
        isGestureEnabled: true, progress: 1, velocity: CGSize(width: 300, height: 0)))
  }

  @Test func closeIsArmedOnlyWhenOpen() {
    #expect(SidebarInteractionPolicy.shouldBeginSurfaceClose(progress: 1, velocity: CGSize(width: -300, height: 10)))
    #expect(!SidebarInteractionPolicy.shouldBeginSurfaceClose(progress: 0.5, velocity: CGSize(width: -300, height: 10)))
    #expect(!SidebarInteractionPolicy.shouldBeginSurfaceClose(progress: 1, translation: CGSize(width: -5, height: 0)))
  }

  @Test func progressIsClamped() {
    #expect(SidebarInteractionPolicy.progress(startProgress: 0, translationWidth: 500, openOffset: 250) == 1)
    #expect(SidebarInteractionPolicy.progress(startProgress: 0.5, translationWidth: -500, openOffset: 250) == 0)
    #expect(SidebarInteractionPolicy.progress(startProgress: 0, translationWidth: 125, openOffset: 250) == 0.5)
  }

  @Test func releasedDragOpensPastTheThreshold() {
    let controller = SidebarGestureController(geometry: SidebarGeometry(width: 400, maxCornerRadius: 34))
    #expect(
      controller.shouldOpenSidebar(
        translationWidth: 200, predictedEndTranslationWidth: 220, currentProgress: 0.7, startedOpen: false))
    #expect(
      !controller.shouldOpenSidebar(
        translationWidth: 20, predictedEndTranslationWidth: 20, currentProgress: 0.1, startedOpen: false))
  }

  /// A short leftward flick closes an open sidebar even while it is still
  /// mostly open; a drag that barely moved leaves it open.
  @Test func shortFlickClosesAnOpenSidebar() {
    let controller = SidebarGestureController(geometry: SidebarGeometry(width: 400, maxCornerRadius: 34))
    #expect(
      !controller.shouldOpenSidebar(
        translationWidth: -60, predictedEndTranslationWidth: -160, currentProgress: 0.83, startedOpen: true))
    #expect(
      controller.shouldOpenSidebar(
        translationWidth: -10, predictedEndTranslationWidth: -12, currentProgress: 0.97, startedOpen: true))
  }
}

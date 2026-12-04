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
      for ms in 1...450 {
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
        for tick in 1...(hz / 2) {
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
    let onset = SidebarMotion.sample(opening: true, milliseconds: 17)
    #expect(onset.foregroundOpacity == 0 && onset.leadingBlur * 56 < 1)
    #expect(onset.trailingBlur == 0 && onset.pageScale == 1)
    #expect(onset.snapshotOpacity < 0.15)
    let early = SidebarMotion.sample(opening: true, milliseconds: 50)
    #expect(early.leadingBlur > early.trailingBlur)
    #expect(early.list < 0.02 && early.snapshotOpacity < 1)
    let entering = SidebarMotion.sample(opening: true, milliseconds: 83)
    #expect(abs(entering.offset + 76) < 3)
    #expect(abs(entering.list - 0.20) < 0.01 && abs(entering.pageScale - 0.988) < 0.001)
    #expect(entering.controls > entering.list)
    // Once a tap has accelerated, it follows the recorded positions.
    for (ms, x) in [(83.0, 76.0), (100, 62), (117, 50), (150, 32), (200, 15), (250, 7), (300, 2)] {
      let frame = SidebarMotion.sample(opening: true, milliseconds: ms)
      #expect(abs(frame.offset + x) < 2)
    }
    let open = SidebarMotion.sample(opening: true, milliseconds: SidebarMotion.openDuration)
    #expect(open.offset == 0 && open.list == 1 && open.controls == 1)

    let first = SidebarMotion.sample(opening: false, milliseconds: 17)
    #expect(first.offset > -16 && first.offset < -12 && first.controls > 0.95)
    let next = SidebarMotion.sample(opening: false, milliseconds: 33)
    #expect(abs(next.offset + 41) < 2 && next.controls > 0.85)
    let exiting = SidebarMotion.sample(opening: false, milliseconds: 100)
    #expect(abs(exiting.offset + 131) < 2)
    #expect(exiting.newChat > exiting.list && exiting.list > exiting.controls && exiting.controls > 0.1)
    let tail = SidebarMotion.sample(opening: false, milliseconds: 200)
    #expect(tail.list < 0.02 && tail.leadingBlur > tail.trailingBlur)
    let closed = SidebarMotion.sample(opening: false, milliseconds: SidebarMotion.closeDuration)
    #expect(closed.leadingBlur == 0 && closed.trailingBlur == 0)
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
    #expect(abs(early.offset + 31) < 0.001 && early.list > 0 && early.list < 0.08)
    fast.scrub(to: 1)
    let full = fast.frame(at: lift)
    fast.animate(open: true, releaseVelocity: 6, at: lift)
    #expect(fast.interaction == .locked && fast.frame(at: lift).offset == 0)
    #expect(fast.frame(at: lift).list == full.list)
    #expect(fast.remaining(at: lift) > .zero && fast.remaining(at: lift) <= .milliseconds(125))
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
      #expect(partial.remaining(at: release) < .milliseconds(160))
      var lastSpeed = 4 * controller.travel
      var decelerating = false
      for tick in 1...(hz / 5) {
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
      #expect(dragged.offset == -80)
      #expect(dragged.list > 0.4 && dragged.list < 0.5)
      if open {
        #expect(dragged.newChat < dragged.list && dragged.list < dragged.controls)
      } else {
        #expect(dragged.controls == 1 && dragged.newChat == 1)
      }
      motion.scrub(to: position)
      if open {
        #expect(motion.frame().leadingBlur * 56 < 1.5)
        #expect(motion.frame().trailingBlur * 11 < 0.25)
        #expect(motion.frame().foregroundOpacity == 0)
        #expect(motion.frame().snapshotOpacity < 0.5)
      } else {
        #expect(abs(motion.frame().offset + 18) < 5)
      }
      var slow = motion
      slow.animate(open: open, releaseVelocity: 0, at: start)
      motion.animate(open: open, releaseVelocity: sign * 4, at: start)
      #expect(motion.remaining(at: start) < slow.remaining(at: start))
      #expect(motion.remaining(at: start) < .milliseconds(170))
      let initial = motion.progress(at: start.advanced(by: .microseconds(100)))
      #expect(abs((initial - position) * 10_000 - sign * 4) < 0.05)
      let final = start.advanced(by: motion.remaining(at: start))
      let lastTick = motion.progress(at: final.advanced(by: .milliseconds(-8)))
      #expect(abs(lastTick - (open ? 1 : 0)) * controller.travel < 0.01)
      let middle = motion.progress(at: start.advanced(by: .milliseconds(80)))
      #expect(open ? middle > 0.8 : middle < 0.2)
      let coast = motion.frame(at: start.advanced(by: .milliseconds(80)))
      if open {
        #expect(coast.offset > -32 && coast.offset < -20)
        #expect(coast.list > 0.55 && coast.list < 0.7)
        #expect(coast.newChat > coast.controls && coast.controls > coast.list)
        #expect(coast.leadingBlur > coast.trailingBlur && coast.trailingBlur > coast.list)
      } else {
        #expect(coast.newChat > coast.list && coast.list > coast.controls && coast.controls > 0)
      }
      var previous = motion.frame(at: start)
      for tick in 1...21 {
        let frame = motion.frame(at: start.advanced(by: .milliseconds(tick * 8)))
        let (a, b) = open ? (previous, frame) : (frame, previous)
        #expect(a.offset <= b.offset && a.list <= b.list && a.controls <= b.controls)
        #expect(a.leadingBlur <= b.leadingBlur && a.trailingBlur <= b.trailingBlur)
        #expect(a.pageScale >= b.pageScale && a.transmission >= b.transmission)
        previous = frame
      }
      let end = motion.progress(at: start.advanced(by: .milliseconds(170)))
      #expect(end == (open ? 1 : 0))

      let caught = start.advanced(by: .milliseconds(38))
      let frame = motion.frame(at: caught)
      var interrupted = motion
      interrupted.beginScrubbing(at: caught)
      #expect(interrupted.frame().offset == frame.offset && interrupted.frame().controls == frame.controls)
      interrupted.scrub(to: interrupted.progress() - 0.01)
      #expect(abs(interrupted.frame().offset - frame.offset + 1.8) < 0.001)
      motion.animate(open: !open, releaseVelocity: -sign, at: caught)
      let reversed = motion.frame(at: caught)
      #expect(frame.offset == reversed.offset && frame.list == reversed.list)
      #expect(frame.leadingBlur == reversed.leadingBlur && frame.trailingBlur == reversed.trailingBlur)
      #expect(frame.snapshotOpacity == reversed.snapshotOpacity)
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

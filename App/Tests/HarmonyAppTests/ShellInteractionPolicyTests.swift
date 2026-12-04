import CoreGraphics
import Foundation
import Testing

@testable import HarmonyApp

@Suite struct ShellInteractionPolicyTests {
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
    let controller = SidebarGestureController(geometry: SidebarGeometry(width: 400))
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
    let controller = SidebarGestureController(geometry: SidebarGeometry(width: 400))
    #expect(
      !controller.shouldOpenSidebar(
        translationWidth: -60, predictedEndTranslationWidth: -160, currentProgress: 0.83, startedOpen: true))
    #expect(
      controller.shouldOpenSidebar(
        translationWidth: -10, predictedEndTranslationWidth: -12, currentProgress: 0.97, startedOpen: true))
  }

  @Test func dismissalOverlapsBothLayersBeforeTheChatBecomesSharp() {
    let open = SidebarMotion(progress: 1)
    let middle = SidebarMotion(progress: 0.5)
    let closed = SidebarMotion(progress: 0)

    #expect(open.foregroundOpacity > middle.foregroundOpacity)
    #expect(middle.foregroundOpacity > closed.foregroundOpacity)
    #expect(middle.backdropOpacity > closed.backdropOpacity)
    #expect(middle.backdropOpacity < open.backdropOpacity)
    #expect(middle.overlap > open.overlap)
    #expect(middle.overlap > closed.overlap)
    #expect(middle.foregroundOffset(travel: 60) < open.foregroundOffset(travel: 60))
  }
}

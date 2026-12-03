#if os(iOS)
  import Testing
  import UIKit

  @testable import HarmonyApp

  /// How the sidebar's window-level pans share touches with what is under
  /// the finger, on real UIKit recognizers.
  @MainActor
  @Suite struct SidebarGestureRecognizerTests {
    /// A swipe on the sidebar or the page never also taps what it started
    /// on: once a sidebar pan has the touch, only a scroll view's own pan
    /// keeps tracking it.
    @Test func testSidebarPanLetsOnlyScrollingRunAlongside() {
      let scrollView = UIScrollView()
      #expect(SidebarPanCompanions.mayRecognize(alongside: scrollView.panGestureRecognizer))

      let row = UIView()
      let tap = UITapGestureRecognizer()
      let press = UILongPressGestureRecognizer()
      let otherPan = UIPanGestureRecognizer()
      for recognizer in [tap, press, otherPan] { row.addGestureRecognizer(recognizer) }
      #expect(!SidebarPanCompanions.mayRecognize(alongside: tap))
      #expect(!SidebarPanCompanions.mayRecognize(alongside: press))
      #expect(!SidebarPanCompanions.mayRecognize(alongside: otherPan))

      // A tap added to a scroll view is still a tap.
      let tapOnScrollView = UITapGestureRecognizer()
      scrollView.addGestureRecognizer(tapOnScrollView)
      #expect(!SidebarPanCompanions.mayRecognize(alongside: tapOnScrollView))
    }

    /// The sidebar opens from the window's left screen edge only, and the
    /// opening swipe fails a tap under the finger rather than sharing it.
    @Test func testOpenPanIsALeftScreenEdgeSwipeThatFailsTaps() throws {
      let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
      let host = SidebarOpenPanHostView()
      window.addSubview(host)
      host.update(isEnabled: true)

      let edgePans = (window.gestureRecognizers ?? []).compactMap { $0 as? UIScreenEdgePanGestureRecognizer }
      let openPan = try #require(edgePans.first { $0.delegate === host })
      #expect(openPan.edges == .left)
      #expect(openPan.isEnabled)

      let tap = UITapGestureRecognizer()
      UIView().addGestureRecognizer(tap)
      #expect(host.gestureRecognizer(openPan, shouldRecognizeSimultaneouslyWith: tap) == false)
      #expect(host.gestureRecognizer(openPan, shouldRecognizeSimultaneouslyWith: UIScrollView().panGestureRecognizer))

      host.update(isEnabled: false)
      #expect(!openPan.isEnabled)
    }

    /// The close pan fails a sidebar row's tap under the finger.
    @Test func testClosePanFailsTheRowTapUnderTheFinger() throws {
      let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
      let host = SidebarSurfacePanHostView()
      window.addSubview(host)

      let closePan = try #require((window.gestureRecognizers ?? []).first { $0.delegate === host })
      let rowTap = UITapGestureRecognizer()
      UIView().addGestureRecognizer(rowTap)
      #expect(host.gestureRecognizer(closePan, shouldRecognizeSimultaneouslyWith: rowTap) == false)
    }
  }
#endif

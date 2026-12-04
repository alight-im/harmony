#if os(iOS)
  import Testing
  import UIKit

  @testable import HarmonyApp

  /// How the sidebar's window-level pans share touches with what is under
  /// the finger, on real UIKit recognizers.
  @MainActor
  @Suite struct SidebarGestureRecognizerTests {
    @Test func onlyScrollPansWaitForSidebarDirection() {
      let scrollView = UIScrollView()
      #expect(SidebarPanCompanions.shouldWaitForSidebar(scrollView.panGestureRecognizer))

      let row = UIView()
      let tap = UITapGestureRecognizer()
      let press = UILongPressGestureRecognizer()
      let otherPan = UIPanGestureRecognizer()
      for recognizer in [tap, press, otherPan] { row.addGestureRecognizer(recognizer) }
      #expect(!SidebarPanCompanions.shouldWaitForSidebar(tap))
      #expect(!SidebarPanCompanions.shouldWaitForSidebar(press))
      #expect(!SidebarPanCompanions.shouldWaitForSidebar(otherPan))

      // A tap added to a scroll view is still a tap.
      let tapOnScrollView = UITapGestureRecognizer()
      scrollView.addGestureRecognizer(tapOnScrollView)
      #expect(!SidebarPanCompanions.shouldWaitForSidebar(tapOnScrollView))
    }

    /// The window can receive an opening swipe from its interior. Navigation
    /// keeps its Back gesture, and a tap cannot fire while the drawer opens.
    @Test func openPanAcceptsInteriorSwipesAndYieldsToNavigation() throws {
      let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
      let navigation = UINavigationController(rootViewController: UIViewController())
      // A hidden test window can defer loading its root controller. Attach
      // the navigation view so the host receives didMoveToWindow.
      window.addSubview(navigation.view)
      navigation.pushViewController(UIViewController(), animated: false)
      let host = SidebarOpenPanHostView()
      navigation.view.addSubview(host)
      try #require(host.window === window)
      host.update(isEnabled: true)

      let pans = (window.gestureRecognizers ?? []).compactMap { $0 as? UIPanGestureRecognizer }
      let openPan = try #require(pans.first { $0.delegate === host })
      #expect(!(openPan is UIScreenEdgePanGestureRecognizer))
      #expect(openPan.isEnabled)
      let back = try #require(navigation.interactivePopGestureRecognizer)
      #expect(host.gestureRecognizer(openPan, shouldRequireFailureOf: back))

      let tap = UITapGestureRecognizer()
      UIView().addGestureRecognizer(tap)
      #expect(!host.gestureRecognizer(openPan, shouldBeRequiredToFailBy: tap))
      let scroll = UIScrollView()
      #expect(host.gestureRecognizer(openPan, shouldBeRequiredToFailBy: scroll.panGestureRecognizer))

      host.update(isEnabled: false)
      #expect(!openPan.isEnabled)
    }

    @Test func zoomPagesKeepTheSwipeUntilBackCompletes() {
      let grid = UIViewController()
      let navigation = UINavigationController(rootViewController: grid)
      navigation.loadViewIfNeeded()
      #expect(!SidebarPanTouchFilter.navigationOwnsGesture(from: grid.view))
      let page = UIViewController()
      navigation.pushViewController(page, animated: false)
      let content = UIScrollView()
      page.view.addSubview(content)
      #expect(SidebarPanTouchFilter.navigationOwnsGesture(from: content))
      navigation.popViewController(animated: false)
      #expect(!SidebarPanTouchFilter.navigationOwnsGesture(from: grid.view))
    }

    @Test func selectedReadOnlyTextKeepsItsDrag() {
      let text = UITextView(frame: CGRect(x: 0, y: 0, width: 240, height: 80))
      text.isEditable = false
      text.isSelectable = true
      text.text = "Select this word"
      let point = CGPoint(x: 80, y: 30)
      #expect(!SidebarTouchClassifier.touchStartsInTextInput(in: text, at: point))
      text.selectedRange = NSRange(location: 0, length: 6)
      #expect(SidebarTouchClassifier.touchStartsInTextInput(in: text, at: point))
    }

    /// The close pan fails a sidebar row's tap under the finger.
    @Test func testClosePanFailsTheRowTapUnderTheFinger() throws {
      let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
      let host = SidebarSurfacePanHostView()
      window.addSubview(host)

      let closePan = try #require((window.gestureRecognizers ?? []).first { $0.delegate === host })
      let rowTap = UITapGestureRecognizer()
      UIView().addGestureRecognizer(rowTap)
      #expect(!host.gestureRecognizer(closePan, shouldBeRequiredToFailBy: rowTap))
      let scroll = UIScrollView()
      #expect(host.gestureRecognizer(closePan, shouldBeRequiredToFailBy: scroll.panGestureRecognizer))
    }
  }
#endif

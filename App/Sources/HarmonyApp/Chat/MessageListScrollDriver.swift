#if os(iOS)
  import Observation
  import SwiftUI
  import UIKit

  /// Drives the chat list's UIScrollView: follows the bottom while the person
  /// stays there, pins a sent message to the top, and moves the content with the
  /// composer. Every offset change is immediate; nothing glides.
  @MainActor
  @Observable
  final class MessageListScrollDriver {
    private(set) var shouldShowScrollButton = false
    /// How far the composer covers the list from its bottom edge.
    @ObservationIgnored let composerCover = ComposerCover()

    @ObservationIgnored private weak var scrollView: UIScrollView?
    @ObservationIgnored private var observations: [NSKeyValueObservation] = []
    @ObservationIgnored private var isFollowingBottom = true
    /// Whether streamed growth pulls the list down.
    @ObservationIgnored var followsGrowth = true
    /// Content y of the sent message kept at the top; room below the list
    /// lets it scroll that far, which makes the bottom that spot.
    @ObservationIgnored var pinnedTop: CGFloat? {
      didSet {
        guard pinnedTop != oldValue else { return }
        updateReserve()
        if followsGrowth && isFollowingBottom { onLayoutChanged() }
      }
    }
    /// Room added under the content so the pinned message can reach the top.
    @ObservationIgnored private var reserve: CGFloat = 0
    /// Room kept under the content when the composer moves down, so the
    /// content stays put; scrolling up or new content uses it up.
    @ObservationIgnored private var slack: CGFloat = 0
    /// Status bar above; composer (and the keyboard under it) below.
    @ObservationIgnored private var baseInsets = UIEdgeInsets.zero
    /// Content y of each row's top, for scrolling to a message.
    @ObservationIgnored private(set) var rowTops: [String: CGFloat] = [:]
    /// Whether the server has earlier messages, loaded by `onReachTop` once
    /// the list comes within a screen of its top.
    @ObservationIgnored var hasEarlier = false
    @ObservationIgnored var onReachTop: () -> Void = {}
    /// The first row before rows were added or removed above it. Its move is
    /// taken off the offset, so what shows stays where it is.
    @ObservationIgnored private var held: String?
    @ObservationIgnored private var head: (first: String?, hasEarlier: Bool) = (nil, false)
    @ObservationIgnored private let bottomFollowThreshold: CGFloat = 120
    /// The offset the user last intentionally settled on. Re-asserted across
    /// layout changes so the view is never sent somewhere they didn't choose.
    @ObservationIgnored private var preferredOffsetY: CGFloat?
    /// The composer's top edge in window coordinates, last reported.
    @ObservationIgnored private var composerTop: CGFloat?
    /// Tells the driver when a drag or its deceleration comes to rest.
    @ObservationIgnored private lazy var settle = ScrollSettleDelegate { [weak self] in self?.scrollSettled() }

    func attach(_ scrollView: UIScrollView) {
      guard self.scrollView !== scrollView else { return }
      detach()
      self.scrollView = scrollView
      // The dock draws the bottom edge around its measured glass cutout.
      scrollView.bottomEdgeEffect.isHidden = true
      scrollView.topEdgeEffect.style = .soft
      applyInsets()
      scrollView.decelerationRate = .normal
      scrollView.keyboardDismissMode = .interactive
      scrollView.isDirectionalLockEnabled = true
      scrollView.delegate = settle
      observations = [
        scrollView.observe(\.contentOffset, options: [.new]) { [weak self] _, _ in
          MainActor.assumeIsolated { self?.onScrollObserved() }
        },
        scrollView.observe(\.contentSize, options: [.new]) { [weak self] _, _ in
          MainActor.assumeIsolated { self?.onLayoutChanged() }
        },
        scrollView.observe(\.bounds, options: [.new]) { [weak self] _, _ in
          MainActor.assumeIsolated { self?.onLayoutChanged() }
        },
      ]
      updateStateFromScrollView()
    }

    func detach() {
      observations.removeAll()
      if scrollView?.delegate === settle { scrollView?.delegate = nil }
      scrollView = nil
    }

    /// Records the user's intended position while they are touching the list.
    private func onScrollObserved() {
      guard let scrollView else { return }
      if isTouched(scrollView) || scrollView.isDecelerating {
        preferredOffsetY = scrollView.contentOffset.y
      }
      trimSlack()
      updateStateFromScrollView()
      if hasEarlier, scrollView.contentOffset.y < scrollView.bounds.height - baseInsets.top {
        #if DEBUG
          FrameTimingLog.shared.mark(
            "page-h\(Int(scrollView.contentSize.height))-touch\(isTouched(scrollView) || scrollView.isDecelerating ? 1 : 0)")
        #endif
        onReachTop()
      }
    }

    /// The person let go and the list stopped. Following the bottom survives a
    /// drag that stays near it, so growth during the drag keeps pulling the
    /// list down; at rest it holds only on the bottom itself, or the next
    /// layout change would snap the list down from where they left it.
    private func scrollSettled() {
      guard let scrollView else { return }
      preferredOffsetY = scrollView.contentOffset.y
      if isFollowingBottom, bottomDistance(for: scrollView) > ScrollFollowPolicy.resumeEpsilon {
        isFollowingBottom = false
      }
      updateStateFromScrollView()
    }

    /// The rows are about to change. When what sits above the first row
    /// changes (earlier messages arriving, the spinner going away) and that
    /// row stays, it is held; see `rowLaidOut`.
    func rowsWillChange(first: String?, hasEarlier: Bool, contains: (String) -> Bool) {
      defer { head = (first, hasEarlier) }
      guard first != head.first || hasEarlier != head.hasEarlier,
        let previous = head.first, contains(previous)
      else { return }
      held = previous
    }

    /// A row laid out with its top at `top`. The held row moving is content
    /// added above it, so the offset moves with it, in the same pass.
    func rowLaidOut(_ id: String, top: CGFloat) {
      let old = rowTops[id]
      rowTops[id] = top
      guard id == held, let old, let scrollView else { return }
      held = nil
      let delta = top - old
      guard abs(delta) > 0.25 else { return }
      preferredOffsetY = preferredOffsetY.map { $0 + delta }
      scrollView.contentOffset.y += delta
    }

    private func trimSlack() {
      guard slack > 0, let scrollView else { return }
      let next = max(0, min(slack, restingOffset(for: scrollView) - bareBottomOffset(for: scrollView)))
      guard next == 0 || abs(next - slack) > 0.5 else { return }
      slack = next
      applyInsets()
    }

    private func isTouched(_ scrollView: UIScrollView) -> Bool {
      scrollView.isTracking || scrollView.isDragging
    }

    private func updateReserve() {
      guard let scrollView else { return }
      var next: CGFloat = 0
      if let pinnedTop {
        let visible = scrollView.bounds.height - baseInsets.top - baseInsets.bottom
        next = max(0, visible - (scrollView.contentSize.height - (pinnedTop - 12)))
      }
      guard abs(next - reserve) > 0.5 else { return }
      reserve = next
      applyInsets()
    }

    func setTopInset(_ top: CGFloat) {
      guard abs(top - baseInsets.top) > 0.5 else { return }
      baseInsets.top = top
      applyInsets()
      onLayoutChanged()
    }

    /// The composer's top edge moved to `top`, in window coordinates. Called
    /// from UIKit layout, inside the keyboard's animation when the keyboard
    /// moves, so the inset and offset set here animate with the keyboard.
    /// Going down never moves the content. Going up fills the room left by
    /// an earlier move down first, and lifts the content only when the list
    /// sat on its bottom.
    func composerMoved(to top: CGFloat) {
      composerTop = top
      guard let scrollView, scrollView.window != nil, let container = scrollView.superview else { return }
      let bottom = max(0, container.convert(scrollView.frame, to: nil).maxY - top)
      let delta = bottom - baseInsets.bottom
      guard abs(delta) > 0.5 else { return }
      let offset = scrollView.contentOffset.y
      let wasAtBottom = offset >= bottomOffset(for: scrollView) - 1
      baseInsets.bottom = bottom
      composerCover.height = bottom
      if delta > 0 { slack = max(0, slack - delta) }
      applyInsets()
      updateReserve()
      if delta < 0 {
        slack = max(0, offset - bareBottomOffset(for: scrollView))
        applyInsets()
      } else if wasAtBottom, !isTouched(scrollView) {
        let lifted = bottomOffset(for: scrollView)
        if preferredOffsetY != nil { preferredOffsetY = lifted }
        setOffset(lifted, in: scrollView)
      }
      updateStateFromScrollView()
    }

    private func applyInsets() {
      guard let scrollView else { return }
      var insets = baseInsets
      insets.bottom += reserve + slack
      scrollView.contentInset = insets
      scrollView.verticalScrollIndicatorInsets = baseInsets
    }

    /// A rect in the rows' coordinates, where it is on screen right now.
    func windowRect(_ rect: CGRect) -> CGRect {
      scrollView?.convert(rect, to: nil) ?? rect
    }

    /// Scrolls a message to the upper third of the visible area.
    func scrollToRow(_ id: String) {
      guard let scrollView, let top = rowTops[id] else { return }
      isFollowingBottom = false
      let visible = scrollView.bounds.height - baseInsets.top - baseInsets.bottom
      let target = clampedOffset(top - baseInsets.top - visible / 3, in: scrollView)
      preferredOffsetY = target
      setOffset(target, in: scrollView)
      updateStateFromScrollView()
    }

    /// Holds position across layout changes the user didn't make: stays on
    /// the bottom if following it, otherwise keeps their exact offset.
    private func onLayoutChanged() {
      guard let scrollView else { return }
      if let composerTop { composerMoved(to: composerTop) }
      updateReserve()
      trimSlack()
      if isTouched(scrollView) || scrollView.isDecelerating {
        preferredOffsetY = scrollView.contentOffset.y
        updateStateFromScrollView()
        return
      }
      if isFollowingBottom && followsGrowth {
        setOffset(bottomOffset(for: scrollView), in: scrollView)
        updateStateFromScrollView()
        return
      }
      if let preferred = preferredOffsetY {
        setOffset(clampedOffset(preferred, in: scrollView), in: scrollView)
      }
      updateStateFromScrollView()
    }

    /// Stops the list from following the bottom, for opening a chat at a
    /// specific message.
    func suppressAutoFollow() {
      isFollowingBottom = false
      updateStateFromScrollView()
    }

    func contentChanged(intent: MessageListScrollIntent) {
      updateStateFromScrollView()
      guard isFollowingBottom, followsGrowth else { return }
      scrollToBottom(intent: intent)
    }

    func scrollToBottom(intent _: MessageListScrollIntent) {
      guard let scrollView else { return }
      isFollowingBottom = true
      preferredOffsetY = nil
      if slack > 0 {
        slack = 0
        applyInsets()
      }
      setOffset(bottomOffset(for: scrollView), in: scrollView)
      updateStateFromScrollView()
    }

    private func setOffset(_ y: CGFloat, in scrollView: UIScrollView) {
      guard abs(scrollView.contentOffset.y - y) > 0.5 else { return }
      scrollView.setContentOffset(CGPoint(x: scrollView.contentOffset.x, y: y), animated: false)
    }

    private func clampedOffset(_ y: CGFloat, in scrollView: UIScrollView) -> CGFloat {
      min(max(y, -scrollView.adjustedContentInset.top), bottomOffset(for: scrollView))
    }

    private func updateStateFromScrollView() {
      guard let scrollView else { return }
      let distance = bottomDistance(for: scrollView)
      isFollowingBottom = ScrollFollowPolicy.shouldFollowBottom(
        distanceFromBottom: distance,
        isUserInteracting: isTouched(scrollView) || scrollView.isDecelerating,
        wasFollowing: isFollowingBottom,
        threshold: bottomFollowThreshold
      )
      let nextShouldShowButton = ScrollFollowPolicy.shouldShowScrollToBottomButton(
        isFollowing: isFollowingBottom,
        distanceFromBottom: distance,
        threshold: bottomFollowThreshold
      )
      if shouldShowScrollButton != nextShouldShowButton {
        shouldShowScrollButton = nextShouldShowButton
      }
    }

    /// How far above the bottom the list sits. Pulling past the top is a
    /// rubber band, not distance: it counts as the top.
    private func bottomDistance(for scrollView: UIScrollView) -> CGFloat {
      max(0, bottomOffset(for: scrollView) - restingOffset(for: scrollView))
    }

    /// The offset with any rubber band past the top taken off.
    private func restingOffset(for scrollView: UIScrollView) -> CGFloat {
      max(scrollView.contentOffset.y, -scrollView.adjustedContentInset.top)
    }

    /// The bottom offset without the slack.
    private func bareBottomOffset(for scrollView: UIScrollView) -> CGFloat {
      bottomOffset(for: scrollView) - slack
    }

    private func bottomOffset(for scrollView: UIScrollView) -> CGFloat {
      let visibleHeight = scrollView.bounds.height
      let contentHeight = scrollView.contentSize.height
      let minOffset = -scrollView.adjustedContentInset.top
      let maxOffset = contentHeight + scrollView.adjustedContentInset.bottom - visibleHeight
      return max(minOffset, maxOffset)
    }
  }

  /// Reports the end of a drag that doesn't decelerate, and the end of a
  /// deceleration; content offset observation can't tell when either happens.
  @MainActor
  final class ScrollSettleDelegate: NSObject, UIScrollViewDelegate {
    private let settled: () -> Void

    init(settled: @escaping () -> Void) {
      self.settled = settled
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
      if !decelerate { settled() }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
      settled()
    }
  }

  /// The chat list's scroll view: UIKit scrolling with SwiftUI rows inside.
  struct ChatScrollView<Content: View>: UIViewRepresentable {
    var driver: MessageListScrollDriver
    var topInset: CGFloat
    var first: String?
    var hasEarlier: Bool
    var contains: (String) -> Bool
    var content: Content

    func makeCoordinator() -> Coordinator {
      Coordinator()
    }

    func makeUIView(context: Context) -> HostingScrollView {
      let scrollView = HostingScrollView()
      scrollView.host = context.coordinator.host
      scrollView.contentInsetAdjustmentBehavior = .never
      scrollView.alwaysBounceVertical = true
      scrollView.showsHorizontalScrollIndicator = false
      scrollView.backgroundColor = .clear
      scrollView.addSubview(context.coordinator.host.view)
      context.coordinator.scrollView = scrollView
      driver.attach(scrollView)
      return scrollView
    }

    static func dismantleUIView(_ scrollView: HostingScrollView, coordinator: Coordinator) {
      let host = coordinator.host
      if let parent = host.parent {
        if parent.contentScrollView(for: .top) === scrollView {
          parent.setContentScrollView(nil, for: .top)
        }
        host.willMove(toParent: nil)
      }
      scrollView.host = nil
      host.view.removeFromSuperview()
      host.removeFromParent()
      host.rootView = AnyView(EmptyView())
      coordinator.scrollView = nil
    }

    func updateUIView(_ scrollView: HostingScrollView, context: Context) {
      #if DEBUG
        FrameTimingLog.shared.measure("host-update") {
          updateHost(scrollView, context: context)
        }
      #else
        updateHost(scrollView, context: context)
      #endif
    }

    private func updateHost(_ scrollView: HostingScrollView, context: Context) {
      // The rows take their full height and report it; the scroll view sizes
      // the hosting view from that, which auto layout got wrong for text.
      let coordinator = context.coordinator
      driver.hasEarlier = hasEarlier
      driver.rowsWillChange(first: first, hasEarlier: hasEarlier, contains: contains)
      // Animations from outside the list (the keyboard, the scroll button)
      // must not animate the rows' layout; the rows animate their own state.
      var plain = Transaction()
      plain.disablesAnimations = true
      withTransaction(plain) {
        coordinator.host.rootView = AnyView(
          content
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) {
              $0.size.height
            } action: { [weak coordinator] height in
              coordinator?.scrollView?.contentHeight = height
            }
            // The hosting view gets its new height a layout pass after the
            // rows change, and would center the rows meanwhile, shifting every
            // message by half the change. Pin them to the top instead.
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .coordinateSpace(.named(SendFlight.contentSpaceName))
        )
      }
      driver.attach(scrollView)
      driver.setTopInset(topInset)
    }

    @MainActor
    final class Coordinator {
      let host: UIHostingController<AnyView>
      weak var scrollView: HostingScrollView?

      init() {
        host = UIHostingController(rootView: AnyView(EmptyView()))
        host.safeAreaRegions = []
        host.view.backgroundColor = .clear
      }
    }

    final class HostingScrollView: UIScrollView {
      weak var host: UIViewController?
      var contentHeight: CGFloat = 0 {
        didSet {
          if abs(contentHeight - oldValue) > 0.25 { setNeedsLayout() }
        }
      }

      override func layoutSubviews() {
        #if DEBUG
          FrameTimingLog.shared.measure("host-layout") { layoutHost() }
        #else
          layoutHost()
        #endif
      }

      private func layoutHost() {
        super.layoutSubviews()
        guard let hosted = host?.view else { return }
        let size = CGSize(width: bounds.width, height: contentHeight)
        if hosted.frame.size != size {
          hosted.frame = CGRect(origin: .zero, size: size)
        }
        if contentSize != size {
          contentSize = size
        }
      }

      /// Joins the hosting controller to the view controller tree so its
      /// rows can present sheets and menus, and names this list the page's
      /// top scroll view, so the navigation bar's soft edge follows it.
      override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else { return }
        let parent = sequence(first: next, next: { $0?.next }).first { $0 is UIViewController }
        guard let parent = parent as? UIViewController else { return }
        parent.setContentScrollView(self, for: .top)
        guard let host, host.parent == nil else { return }
        parent.addChild(host)
        host.didMove(toParent: parent)
      }
    }
  }

  /// How far the docked composer covers the list from its bottom edge.
  @MainActor
  @Observable
  final class ComposerCover {
    var height: CGFloat = 0
  }
#endif

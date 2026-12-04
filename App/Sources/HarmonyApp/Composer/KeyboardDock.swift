#if os(iOS) && !targetEnvironment(macCatalyst)
  import Logging
  import SwiftUI
  import UIKit

  /// Hosts the composer in UIKit, pinned just above the keyboard layout guide.
  /// The guide changes inside the keyboard's own animation and follows an
  /// interactive dismissal, so the composer moves exactly with the keyboard,
  /// which a SwiftUI animation can only approximate. With the keyboard down the
  /// guide sits on the bottom safe area.
  struct KeyboardDock<Content: View>: UIViewRepresentable {
    var link: ComposerDockLink
    var metrics: DockedComposerMetrics
    var gap: CGFloat = DockedComposerMetrics.dockGap
    var content: Content

    func makeUIView(context: Context) -> DockView {
      DockView(gap: gap)
    }

    static func dismantleUIView(_ view: DockView, coordinator: ()) {
      view.detach()
    }

    func updateUIView(_ view: DockView, context: Context) {
      link.composer = view.host.view
      view.link = link
      view.metrics = metrics
      view.isAboveTabBar = context.environment.popMoreDestination == nil
      view.setHeld(context.environment.isKeyboardHeld)
      var plain = Transaction()
      plain.disablesAnimations = true
      withTransaction(plain) {
        view.host.rootView = AnyView(
          content
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) {
              $0.size.height
            } action: { [weak view] height in
              view?.setContentHeight(height)
            }
            // Until UIKit takes the new height, keep the composer on
            // its bottom edge so it grows upward.
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        )
      }
    }

    final class DockView: UIView, ComposerBackdropHosting {
      let host = UIHostingController<AnyView>(rootView: AnyView(EmptyView()))
      weak var link: ComposerDockLink?
      var metrics: DockedComposerMetrics?
      var isAboveTabBar = true
      private let backdrop = ComposerEdgeBackdrop()
      private weak var glassMarker: UIView?
      private var glassRadius: CGFloat = 0

      func setGlassMarker(_ marker: UIView, radius: CGFloat) {
        glassMarker = marker
        glassRadius = radius
        updateBackdrop()
      }

      private func updateBackdrop() {
        guard let marker = glassMarker, marker.isDescendant(of: self), !marker.bounds.isEmpty else {
          backdrop.isHidden = true
          return
        }
        backdrop.isHidden = false
        backdrop.layout(glass: marker.convert(marker.bounds, to: self), radius: glassRadius, viewport: bounds)
      }

      private let gap: CGFloat
      private var height: NSLayoutConstraint!
      /// Where the composer rests with the keyboard down.
      private var resting: NSLayoutConstraint!
      /// Keeps the composer above the keyboard layout guide.
      private var following: NSLayoutConstraint!
      /// Keeps the composer above a keyboard the guide missed: the guide can
      /// still report it down when the app comes back with the keyboard
      /// already up. Active only then, so a real keyboard drag keeps
      /// following the guide.
      private var measured: NSLayoutConstraint!
      /// Pins the composer where it was while the keyboard is held.
      private var frozen: NSLayoutConstraint?
      /// What holds it: the sidebar's held keyboard, or the app being away
      /// — while it is away the guide can drop the composer to its rest and
      /// it would come back behind the keyboard.
      private var heldForSidebar = false
      private var appAway = false
      /// A keyboard transition is running: the guide leads then, and the
      /// measured cap — already at the end frame — would snap the composer
      /// to it instead of letting it ride the animation.
      private var keyboardMoving = false
      private var observers: [any NSObjectProtocol] = []

      /// The keyboard guide only pushes the composer up. Where it rests comes
      /// from the window's safe area: the dock ignores the safe area, and
      /// after the keyboard goes away the guide could settle on the screen's
      /// bottom edge and leave the composer a home indicator too low.
      init(gap: CGFloat) {
        self.gap = gap
        super.init(frame: .zero)
        backgroundColor = .clear
        host.safeAreaRegions = []
        host.view.backgroundColor = .clear
        host.view.translatesAutoresizingMaskIntoConstraints = false
        addSubview(backdrop)
        addSubview(host.view)
        keyboardLayoutGuide.usesBottomSafeArea = false
        height = host.view.heightAnchor.constraint(equalToConstant: 0)
        resting = host.view.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -gap)
        // Pulls the composer down as far as the two limits above allow.
        let settle = host.view.bottomAnchor.constraint(equalTo: bottomAnchor)
        settle.priority = .defaultLow
        following = host.view.bottomAnchor.constraint(lessThanOrEqualTo: keyboardLayoutGuide.topAnchor, constant: -gap)
        measured = host.view.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor)
        NSLayoutConstraint.activate([
          host.view.leadingAnchor.constraint(equalTo: leadingAnchor),
          host.view.trailingAnchor.constraint(equalTo: trailingAnchor),
          following,
          resting,
          settle,
          height,
        ])
        let center = NotificationCenter.default
        observers = [
          (UIResponder.keyboardWillShowNotification, "willShow"),
          (UIResponder.keyboardWillHideNotification, nil),
          (UIResponder.keyboardWillChangeFrameNotification, nil),
        ].map { (name, tag) in
          center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
            let frame = (note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue
            let duration =
              (note.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? NSNumber)?.doubleValue ?? 0
            let curve = UInt(
              (note.userInfo?[UIResponder.keyboardAnimationCurveUserInfoKey] as? NSNumber)?.intValue ?? 0)
            // willChangeFrame repeats for every frame of a drag — only the
            // flag, no per-frame state lines.
            MainActor.assumeIsolated {
              guard let self else { return }
              self.keyboardMoving = true
              if let tag { self.logState(tag) }
              #if DEBUG
                FrameTimingLog.shared.mark(tag ?? "kbdChange")
              #endif
              self.link?.onKeyboardFrame?(frame, duration, curve)
              self.driveMeasured(to: frame, duration: duration, curve: curve)
            }
          }
        }
        observers += [
          (UIResponder.keyboardDidShowNotification, "didShow"),
          (UIResponder.keyboardDidHideNotification, "didHide"),
          (UIResponder.keyboardDidChangeFrameNotification, nil),
        ].map { (name, tag) in
          center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            // Once it settles, re-check whether the guide kept up with it.
            MainActor.assumeIsolated {
              self?.keyboardMoving = false
              if let tag { self?.logState(tag) }
              self?.syncMeasured()
            }
          }
        }
        observers += [
          UIApplication.willResignActiveNotification,
          UIApplication.didBecomeActiveNotification,
        ].map { name in
          center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
              self?.appEvent(name == UIApplication.willResignActiveNotification)
            }
          }
        }
      }

      /// The whole dock's state on one line, for finding from the device
      /// log how the composer ended up where it did.
      private func logState(_ why: String) {
        let guide = keyboardLayoutGuide.layoutFrame
        keyboardDockLogger.debug("dock \(why)", metadata: [
          "bounds": "\(bounds)",
          "win": "\(window.map { "\(type(of: $0)) \($0.bounds)" } ?? "nil")",
          "host": "\(host.view.frame)",
          "guideTop": "\(guide.minY)",
          "resting": "\(resting.isActive):\(resting.constant)",
          "following": "\(following.isActive)",
          "measured": "\(measured.isActive):\(measured.constant)",
          "frozen": "\(frozen.map { "\($0.constant)" } ?? "nil")",
          "heldSidebar": "\(heldForSidebar)",
          "appAway": "\(appAway)",
          "moving": "\(keyboardMoving)",
          "isUp": "\(KeyboardVisibility.shared.isUp)",
          "sharedFrame": "\(KeyboardVisibility.shared.frame?.debugDescription ?? "nil")",
          "kbdFrame": "\(KeyboardFacade.currentFrame()?.debugDescription ?? "nil")",
          "hostFrame": "\(KeyboardFacade.inputHostFrame()?.debugDescription ?? "nil")",
        ])
      }

      func detach() {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers.removeAll()
        if link?.composer === host.view { link?.composer = nil }
        link = nil
        if host.parent != nil { host.willMove(toParent: nil) }
        host.view.removeFromSuperview()
        host.removeFromParent()
        host.rootView = AnyView(EmptyView())
      }

      isolated deinit {
        observers.forEach(NotificationCenter.default.removeObserver)
      }

      /// The app resigned or became active: away freezes the composer where
      /// it is, back re-checks the guide against the real keyboard.
      private func appEvent(_ resigning: Bool) {
        appAway = resigning
        logState(resigning ? "resign" : "active")
        refreshPin()
        if !resigning { syncMeasured() }
      }

      /// True when this dock is inside a modal sheet or full-screen cover
      /// (where the tab bar is not visible beneath it).
      private var isPresentedInModal: Bool {
        var responder: UIResponder? = next
        while let current = responder {
          if let vc = current as? UIViewController {
            var ancestor: UIViewController? = vc
            while let parent = ancestor {
              if parent.presentingViewController != nil { return true }
              ancestor = parent.parent
            }
            return false
          }
          responder = current.next
        }
        return false
      }

      /// From the dock's bottom to the composer's resting bottom edge: the
      /// safe area (never less than the gap, so a flat-bottomed window still
      /// clears the tab bar), the gap, and the tab bar's lift when above a tab bar.
      private var restingGap: CGFloat {
        let lift = (isAboveTabBar && !isPresentedInModal) ? (metrics?.tabBarLift ?? 0) : 0
        let windowGap = max(window?.safeAreaInsets.bottom ?? 0, gap) + gap + lift
        guard let window else { return windowGap }
        let spaceBelowDock = max(0, window.bounds.maxY - convert(bounds, to: window).maxY)
        return max(gap, windowGap - spaceBelowDock)
      }

      private func updateResting() {
        let constant = -restingGap
        if abs(resting.constant - constant) > 0.25 {
          resting.constant = constant
          setNeedsLayout()
        }
      }

      override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        updateResting()
        reportWindow()
      }

      /// Tells the window's metrics its height and safe area, which the
      /// toasts' place under the toolbar and the sidebar's edges follow.
      /// Sent from every layout, on attach and whenever the safe area
      /// changes: a window that gets its status bar after the dock's last
      /// layout (a launch, a return from the background) must not leave a
      /// top inset of zero behind.
      private func reportWindow() {
        guard let window else { return }
        metrics?.updateWindow(
          height: window.bounds.height,
          topInset: window.safeAreaInsets.top,
          bottomInset: window.safeAreaInsets.bottom)
      }

      required init?(coder: NSCoder) { nil }

      /// While the keyboard is held — by the sidebar, or by the app being
      /// away — the composer stays exactly where it is: the guide and the
      /// resting place stop counting until it is let go, by which time the
      /// real keyboard is back where it was.
      func setHeld(_ held: Bool) {
        guard held != heldForSidebar else { return }
        heldForSidebar = held
        logState("held:\(held)")
        refreshPin()
      }

      private func refreshPin() {
        let held = heldForSidebar || appAway
        if held, frozen == nil {
          layoutIfNeeded()
          let pin = host.view.bottomAnchor.constraint(
            equalTo: bottomAnchor, constant: host.view.frame.maxY - bounds.height)
          NSLayoutConstraint.deactivate([following, resting])
          measured.isActive = false
          pin.isActive = true
          frozen = pin
          logState("freeze")
        } else if !held, let pin = frozen {
          pin.isActive = false
          frozen = nil
          NSLayoutConstraint.activate([following, resting])
          setNeedsLayout()
          layoutIfNeeded()
          syncMeasured()
        }
      }

      /// A keyboard notification that carries the move's end frame: drive
      /// the measured cap to it with the keyboard's own duration and curve,
      /// so the composer rides the move even where the guide cannot see the
      /// keyboard at all. Where the guide works, the measured cap lands on
      /// the same place the guide reaches.
      private func driveMeasured(to frame: CGRect?, duration: TimeInterval, curve: UInt) {
        guard bounds.height > 1, frozen == nil, let top = keyboardTop(from: frame) else { return }
        measured.constant = top - gap - bounds.height
        measured.isActive = true
        UIView.animate(
          withDuration: duration,
          delay: 0,
          options: UIView.AnimationOptions(rawValue: curve << 16).union(.beginFromCurrentState)
        ) {
          self.layoutIfNeeded()
        }
      }

      /// When a keyboard is really up but the guide reports its top below
      /// where it is — it can miss by the tab bar's height, not only by
      /// reading the keyboard as down — a measured cap takes over from the
      /// guide until a real keyboard event makes them agree again. A missed
      /// frame in the other direction is left to the guide: the measurements
      /// return nil both when the keyboard is down and when it cannot be
      /// found.
      private func syncMeasured() {
        guard window != nil, bounds.height > 1, frozen == nil, !keyboardMoving else { return }
        guard let topInDock = measuredKeyboardTop() else {
          if measured.isActive {
            measured.isActive = false
            setNeedsLayout()
            logState("measured off")
          }
          return
        }
        // Once the guide has been caught out it stays caught out for the rest
        // of this keyboard: it can flicker between the real top and a stale
        // one (the tab bar's) from one layout pass to the next, and releasing
        // the cap on a stale pass lets the composer drop behind the keyboard.
        if keyboardLayoutGuide.layoutFrame.minY > topInDock + 4 || measured.isActive {
          let constant = topInDock - gap - bounds.height
          guard !measured.isActive || abs(measured.constant - constant) > 0.25 else { return }
          measured.constant = constant
          measured.isActive = true
          setNeedsLayout()
          logState("measured on")
        }
      }

      /// Where a keyboard's top edge really is, in dock coordinates, when
      /// the guide cannot say: the keyboard's own frame first, then the
      /// input host in its window, else the end frame the shared keyboard
      /// visibility last saw while one is up — known even to a dock made
      /// after the keyboard was already on screen.
      private func measuredKeyboardTop() -> CGFloat? {
        keyboardTop(from: KeyboardFacade.currentFrame())
          ?? keyboardTop(from: KeyboardFacade.inputHostFrame())
          ?? (KeyboardVisibility.shared.isUp ? keyboardTop(from: KeyboardVisibility.shared.frame) : nil)
      }

      /// A frame's top edge in dock coordinates, or nil when it cannot be a
      /// keyboard's: launch and app-switch can post a change-frame note with
      /// an empty frame or one parked high in the window, and driving to
      /// that would send the composer off the top of the screen. A docked
      /// keyboard's top edge is always in the window's bottom half — a
      /// floating iPad keyboard that isn't leaves the move to the guide.
      private func keyboardTop(from frame: CGRect?) -> CGFloat? {
        guard let window, let frame, frame.height > 1, frame.minY > window.bounds.midY
        else { return nil }
        return frame.minY - convert(.zero, to: window).y
      }

      func setContentHeight(_ value: CGFloat) {
        guard abs(height.constant - value) > 0.25 else { return }
        #if DEBUG
          FrameTimingLog.shared.mark("height\(Int(value))")
        #endif
        height.constant = value
        setNeedsLayout()
      }

      /// Touches outside the composer reach the chat underneath.
      override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit === self ? nil : hit
      }

      override func layoutSubviews() {
        updateResting()
        super.layoutSubviews()
        updateBackdrop()
        guard let window else { return }
        syncMeasured()
        reportWindow()
        link?.moved(to: host.view.convert(CGPoint.zero, to: window).y)
      }

      /// Joins the hosting controller to the view controller tree so the
      /// composer can present sheets and menus.
      override func didMoveToWindow() {
        super.didMoveToWindow()
        // A dock made while the keyboard is already up gets no notification
        // to re-check the guide — check on attach.
        logState("attach")
        syncMeasured()
        reportWindow()
        guard host.parent == nil, window != nil else { return }
        let parent = sequence(first: next, next: { $0?.next }).first { $0 is UIViewController }
        guard let parent = parent as? UIViewController else { return }
        parent.addChild(host)
        host.didMove(toParent: parent)
      }
    }
  }

  /// The dock's state lines, sent to the server with the rest of the device
  /// log — how the composer ended up where it did.
  private let keyboardDockLogger = Logger(label: "harmony.keyboard-dock")
#endif

import HarmonyClient
import HarmonyCore
import AlightUIOutsiderUI
import SwiftUI

#if os(iOS)
  import UIKit
#endif

/// On an iPhone or an upright iPad the sidebar floats over a stationary page; on
/// an iPad in landscape and on a Mac the sidebar stays beside it, like most
/// iPadOS apps, shown and hidden with the toolbar's sidebar button.
struct ExpandingSidebarShellView: View {
  @Environment(AppModel.self) private var model
  #if os(iOS)
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase
    @State private var backdrop = SidebarBackdropCapture()
    @State private var activeLayout: PageLayout?

    /// The window traits that determine whether the frozen page still fits.
    private struct PageLayout: Equatable {
      let size: CGSize
      let colorScheme: ColorScheme
    }
  #endif
  @State private var sidebarStore = SidebarPresentationStore()
  @State private var dragStartProgress: CGFloat = 0
  @State private var activeSidebarDragSource: SidebarDragSource?
  @State private var renderedSidebarProgress: CGFloat = 0
  @State private var playback = SidebarPlayback()
  @State private var settleRequest: SidebarSettleRequest?
  @State private var settleSerial = 0
  @State private var pendingNavigation: PendingNavigation?
  @State private var keyboardCapture = SidebarKeyboardCapture()
  /// Whether the sidebar sits beside the surface (iPad in landscape).
  @State private var sidebarIsPinned = false
  /// Whether the person hid the pinned sidebar with the toolbar button.
  @State private var pinnedSidebarHidden = false
  /// What the sidebar asked to show over the whole window.
  @State private var presentation: ShellPresentation?
  @Namespace private var settingsZoomNamespace

  /// Where a sidebar drag started.
  private enum SidebarDragSource {
    case surface
    case openPan
  }

  var body: some View {
    GeometryReader { proxy in
      let geometry = SidebarGeometry(width: proxy.size.width, maxCornerRadius: cornerRadius)
      let pinned = Self.pinsSidebar(size: proxy.size)
      #if os(iOS)
        let layout = PageLayout(size: proxy.size, colorScheme: colorScheme)
      #endif
      Group {
        if pinned {
          pinnedShell
        } else if Platform.isTouchDevice {
          compactShell(geometry: geometry)
        } else {
          regularShell
        }
      }
      .onChange(of: pinned, initial: true) { _, now in sidebarIsPinned = now }
      // iOS can temporarily change appearance for app switcher snapshots.
      // Invalidate captures on layout changes and interruptions.
      #if os(iOS)
        .onChange(of: scenePhase == .active ? layout : nil, initial: true) { _, current in
          guard let current else { return }
          if let activeLayout, activeLayout != current { backdrop.clear() }
          activeLayout = current
        }
      #endif
    }
    .ignoresSafeArea()
    .coordinateSpace(name: "harmony.shell.window")
    .alightSurface(.sidebar)
    .overlay {
      if presentation == .settings && !Platform.isPhone {
        SettingsView { presentation = nil }.alightSurface(.page)
      }
    }
    // Presented from the shell's root, never from the sidebar's own host,
    // so a sheet covers the sidebar and the page alike.
    .overlay {
      ShellPresentationHost(
        presentation: $presentation,
        settingsZoomNamespace: settingsZoomNamespace,
        navigate: navigate
      )
    }
    .environment(sidebarStore)
    .environment(\.openSidebar, OpenSidebarAction { openSidebar() })
    .environment(\.presentFromShell, PresentFromShellAction { presentation = $0 })
    .environment(\.settingsZoomNamespace, settingsZoomNamespace)
    .task(id: settleRequest) { await settle() }
    .task(id: pendingNavigation) { await commitNavigation() }
    #if os(iOS)
      .task(id: backdrop.generation) { await backdrop.prepare() }
      .onChange(of: model.route) { backdrop.clear() }
      .onChange(of: model.selectedTab) { backdrop.clear() }
      .onChange(of: scenePhase) { _, phase in
        if phase != .active { backdrop.clear() }
      }
    #endif
    .onDisappear { playback.stop() }
    // A finished reply taps wherever the person is, to tell them it is ready.
    .onChange(of: model.replyingConversations) { before, now in
      if !before.isSubset(of: now) { Haptics.tap(.soft) }
    }
  }

  private var cornerRadius: CGFloat {
    #if os(iOS)
      if UIDevice.current.userInterfaceIdiom == .phone { return 55 }
    #endif
    return 34
  }

  // MARK: Shells

  private func compactShell(geometry: SidebarGeometry) -> some View {
    ZStack(alignment: .leading) {
      mainSurface(geometry: geometry)
        .overlay {
          if playback.interaction != .page {
            SidebarSurfaceShieldView {
              if playback.interaction == .sidebar { closeSidebar() }
            }
            .accessibilityHidden(true)
          }
        }
        .zIndex(0)
      floatingSidebar(geometry: geometry)
        .zIndex(2)
      #if os(iOS)
        SidebarOpenPanBridge(
          backdrop: backdrop,
          isEnabled: sidebarStore.isHorizontalGestureEnabled,
          shouldBegin: { shouldBeginSidebarOpenPan(velocity: $0) },
          onChanged: { handleSidebarOpenPanChanged($0, geometry: geometry) },
          onEnded: { handleSidebarOpenPanEnded($0, geometry: geometry) }
        )
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .zIndex(3)
        SidebarSurfacePanBridge(
          shouldBegin: { shouldBeginSurfacePan(velocity: $0) },
          onChanged: { handleSurfacePanChanged($0, geometry: geometry) },
          onEnded: { handleSurfacePanEnded($0, geometry: geometry) }
        )
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .zIndex(3)
      #else
        if sidebarStore.progress <= 0.01 && sidebarStore.isHorizontalGestureEnabled {
          SidebarOpenEdgeHandleView { horizontalDragGesture(geometry: geometry) }
            .zIndex(3)
        }
      #endif
    }
    .task { await keyboardCapture.watchKeyboard() }
    .onAppear {
      renderedSidebarProgress = sidebarStore.progress
      playback.reset(open: sidebarStore.isOpen)
    }
    .onChange(of: sidebarStore.progress) { _, progress in
      guard activeSidebarDragSource == nil, sidebarStore.state != .dragging else { return }
      guard progress != renderedSidebarProgress else { return }
      transition(open: progress >= 0.5)
    }
  }

  private func floatingSidebar(geometry: SidebarGeometry) -> some View {
    let isInteractive = playback.interaction == .sidebar
    return Group {
      #if os(iOS)
        // The page's keyboard can stay up, held transparent, behind the open
        // sidebar; the sidebar must not see it at all (``KeyboardFreeHost``).
        // The host reaches just past the window's bottom, so a held keyboard
        // never moves the list's soft edge (`SidebarLayerView.bottomOverhang`).
        KeyboardFreeHost(bottomOverhang: SidebarLayerView.bottomOverhang) {
          SidebarLayerView(navigate: navigate, show: showBehindSidebar, playback: playback)
        }
        .ignoresSafeArea()
        .frame(width: geometry.width)
        .frame(maxHeight: .infinity)
      #else
        SidebarLayerView(navigate: navigate, show: showBehindSidebar, playback: playback)
          .frame(width: geometry.width)
          .frame(maxHeight: .infinity)
      #endif
    }
    .opacity(playback.interaction == .page ? 0 : 1)
    .allowsHitTesting(isInteractive)
    .accessibilityHidden(!isInteractive)
  }

  private func mainSurface(geometry: SidebarGeometry) -> some View {
    MainContentSurfaceView()
      .environment(\.isKeyboardHeld, isKeyboardHeld)
      #if os(iOS)
        .modifier(PageBackdrop(playback: playback, backdrop: backdrop, keyboard: keyboardCapture.facade))
      #endif
      // While the sidebar opens or is open, the page's scroll views are
      // switched off without turning hit testing off (which would send a held
      // keyboard down).
      .scrollDisabled(playback.interaction != .page)
      .accessibilityHidden(playback.interaction != .page)
      .frame(width: geometry.width)
      .contentShape(Rectangle())
      #if os(macOS)
        .modifier(
          SidebarDragGestureModifier(
            isEnabled: true,
            mask: clampedRenderedSidebarProgress > 0.01 ? .all : .gesture,
            gesture: horizontalDragGesture(geometry: geometry)
          ))
      #endif
  }

  /// Whether the keyboard is held as a snapshot: the page keeps its layout
  /// meanwhile, whatever the transparent keyboard does.
  private var isKeyboardHeld: Bool {
    #if os(iOS)
      keyboardCapture.facade != nil
    #else
      false
    #endif
  }

  /// Whether an iPad window of `size` keeps the sidebar beside the page:
  /// in landscape, where there is room for both, as iPadOS apps do.
  static func pinsSidebar(size: CGSize) -> Bool {
    #if os(iOS) && !targetEnvironment(macCatalyst)
      UIDevice.current.userInterfaceIdiom == .pad && size.width > size.height && size.width >= 900
    #else
      false
    #endif
  }

  /// The iPad landscape shell: the sidebar beside the page, never a drawer.
  private var pinnedShell: some View {
    HStack(spacing: 0) {
      if !pinnedSidebarHidden {
        SidebarLayerView(navigate: navigate, show: showBehindSidebar)
          .frame(width: 320)
          .transition(.move(edge: .leading))
      }
      MainContentSurfaceView()
    }
  }

  private var regularShell: some View {
    HStack(spacing: 0) {
      SidebarLayerView(navigate: navigate, show: showBehindSidebar)
        .frame(width: 320)
      MainContentSurfaceView()
    }
  }

  private var clampedRenderedSidebarProgress: CGFloat {
    min(max(renderedSidebarProgress, 0), 1)
  }

  // MARK: Navigation

  /// Closes the sidebar and shows what it asked for once it is shut.
  private func navigate(_ navigation: PendingNavigation) {
    if Platform.isTouchDevice && !sidebarIsPinned {
      keyboardCapture.drop()
      closeSidebar()
      pendingNavigation = navigation
    } else {
      Haptics.selection()
      apply(navigation)
    }
  }

  /// Shows `navigation` on the surface behind the sidebar and leaves the
  /// sidebar where it is, with animations off so the surface changes at once.
  private func showBehindSidebar(_ navigation: PendingNavigation) {
    var transaction = Transaction()
    transaction.disablesAnimations = true
    withTransaction(transaction) { apply(navigation) }
  }

  /// Waits for the sidebar's close animation, then commits the navigation with
  /// animations off so the new screen appears at once instead of fighting it.
  private func commitNavigation() async {
    guard let navigation = pendingNavigation else { return }
    await Task.sleepUnlessCancelled(for: Constants.sidebarRouteCommitDelay)
    guard !Task.isCancelled else { return }
    var transaction = Transaction()
    transaction.disablesAnimations = true
    #if os(iOS) && DEBUG
      FrameTimingLog.shared.mark("navigate")
    #endif
    withTransaction(transaction) { apply(navigation) }
    #if os(iOS) && DEBUG
      FrameTimingLog.shared.mark("navigated")
    #endif
    pendingNavigation = nil
  }

  private func apply(_ navigation: PendingNavigation) {
    switch navigation {
    case .conversation(let id, let project, let kind):
      model.show(conversation: id, project: project, kind: kind)
    case .newConversation:
      model.startNewConversation()
    case .page(let route):
      model.route = route
    }
  }

  private func openSidebar() {
    // Beside the page, the toolbar's sidebar button shows and hides it.
    if sidebarIsPinned {
      withAnimation(Constants.sidebarAnimation) { pinnedSidebarHidden.toggle() }
      return
    }
    holdKeyboard()
    transition(open: true)
  }

  // MARK: Dragging

  private func horizontalDragGesture(geometry: SidebarGeometry) -> some Gesture {
    DragGesture(minimumDistance: 12, coordinateSpace: .local)
      .onChanged { value in
        if activeSidebarDragSource == nil {
          guard shouldBeginSidebarDrag(value) else { return }
          beginDrag(.surface)
        }
        guard activeSidebarDragSource == .surface else { return }
        updateRenderedSidebarProgress(translationWidth: value.translation.width, geometry: geometry)
      }
      .onEnded { value in
        guard activeSidebarDragSource == .surface else { return }
        activeSidebarDragSource = nil
        dismissKeyboard()
        finishSidebarGesture(
          translationWidth: value.translation.width,
          predictedEndTranslationWidth: value.predictedEndTranslation.width,
          velocity: value.velocity.width,
          geometry: geometry
        )
      }
  }

  private func shouldBeginSidebarDrag(_ value: DragGesture.Value) -> Bool {
    let horizontal = value.translation.width
    guard abs(horizontal) >= 18, abs(horizontal) > abs(value.translation.height) * 1.35 else { return false }
    if !sidebarStore.isHorizontalGestureEnabled && clampedRenderedSidebarProgress <= 0.01 { return false }
    if clampedRenderedSidebarProgress <= 0.01 { return horizontal > 0 }
    if clampedRenderedSidebarProgress >= 0.99 { return horizontal < 0 }
    return true
  }

  private func handleSidebarOpenPanChanged(_ value: SidebarOpenPanValue, geometry: SidebarGeometry) {
    if activeSidebarDragSource == nil {
      guard sidebarStore.isHorizontalGestureEnabled,
        clampedRenderedSidebarProgress <= SidebarInteractionPolicy.closedProgress
      else { return }
      holdKeyboard()
      beginDrag(.openPan)
    }
    guard activeSidebarDragSource == .openPan else { return }
    updateRenderedSidebarProgress(translationWidth: value.translation.width, geometry: geometry)
  }

  private func handleSidebarOpenPanEnded(_ value: SidebarOpenPanValue, geometry: SidebarGeometry) {
    guard activeSidebarDragSource == .openPan else { return }
    // The final touch can travel beyond the last .changed event.
    updateRenderedSidebarProgress(translationWidth: value.translation.width, geometry: geometry)
    activeSidebarDragSource = nil
    finishSidebarGesture(
      translationWidth: value.translation.width,
      predictedEndTranslationWidth: value.predictedEndTranslation.width,
      velocity: value.velocity.width,
      geometry: geometry
    )
  }

  /// Touches on a presented sheet never reach the pan (SidebarPanTouchFilter).
  private func shouldBeginSidebarOpenPan(velocity: CGSize) -> Bool {
    // The Bot timeline reserves a rightward drag for quoting a message.
    model.selectedTab != .bot && SidebarInteractionPolicy.shouldBeginOpenPan(
      isGestureEnabled: sidebarStore.isHorizontalGestureEnabled,
      progress: clampedRenderedSidebarProgress,
      velocity: velocity
    )
  }

  private func shouldBeginSurfacePan(velocity: CGSize) -> Bool {
    SidebarInteractionPolicy.shouldBeginSurfaceClose(progress: clampedRenderedSidebarProgress, velocity: velocity)
  }

  private func handleSurfacePanChanged(_ value: SidebarOpenPanValue, geometry: SidebarGeometry) {
    if activeSidebarDragSource == nil {
      guard
        SidebarInteractionPolicy.shouldBeginSurfaceClose(
          progress: clampedRenderedSidebarProgress, translation: value.translation)
      else { return }
      beginDrag(.surface)
    }
    guard activeSidebarDragSource == .surface else { return }
    updateRenderedSidebarProgress(translationWidth: value.translation.width, geometry: geometry)
  }

  private func handleSurfacePanEnded(_ value: SidebarOpenPanValue, geometry: SidebarGeometry) {
    guard activeSidebarDragSource == .surface else { return }
    activeSidebarDragSource = nil
    finishSidebarGesture(
      translationWidth: value.translation.width,
      predictedEndTranslationWidth: value.predictedEndTranslation.width,
      velocity: value.velocity.width,
      geometry: geometry
    )
  }

  private func closeSidebar() {
    #if os(iOS) && DEBUG
      FrameTimingLog.shared.begin("sidebar closing")
    #endif
    // A held keyboard comes back once the sidebar has closed.
    if !keyboardCapture.isHolding { dismissKeyboard() }
    transition(open: false)
  }

  private func finishSidebarGesture(
    translationWidth: CGFloat, predictedEndTranslationWidth: CGFloat, velocity: CGFloat, geometry: SidebarGeometry
  ) {
    let controller = SidebarGestureController(geometry: geometry)
    let shouldOpen = controller.shouldOpenSidebar(
      translationWidth: translationWidth,
      predictedEndTranslationWidth: predictedEndTranslationWidth,
      currentProgress: clampedRenderedSidebarProgress,
      startedOpen: dragStartProgress >= 0.5
    )
    #if os(iOS) && DEBUG
      if !shouldOpen { FrameTimingLog.shared.begin("sidebar closing") }
    #endif
    transition(open: shouldOpen, releaseVelocity: velocity / max(controller.travel, 1))
    if shouldOpen { holdKeyboard() }
  }

  private func beginDrag(_ source: SidebarDragSource) {
    stopScrolling()
    capturePageIfNeeded()
    settleRequest = nil
    activeSidebarDragSource = source
    playback.beginScrubbing()
    dragStartProgress = playback.motion.progress()
    sidebarStore.beginDragging()
  }

  private func updateRenderedSidebarProgress(translationWidth: CGFloat, geometry: SidebarGeometry) {
    let controller = SidebarGestureController(geometry: geometry)
    let next = SidebarInteractionPolicy.progress(
      startProgress: dragStartProgress, translationWidth: translationWidth, openOffset: controller.travel)
    renderedSidebarProgress = next
    playback.scrub(to: next)
    // No settle while dragging: holding a finger still mid-drag must never
    // snap the sidebar underneath it. Settling starts when a gesture ends or
    // a programmatic open or close happens.
  }

  // MARK: Settling

  private func transition(open: Bool, releaseVelocity: Double? = nil) {
    if playback.interaction != .locked { stopScrolling() }
    if open { capturePageIfNeeded() }
    playback.animate(open: open, releaseVelocity: releaseVelocity)
    renderedSidebarProgress = open ? 1 : 0
    sidebarStore.snap(open: open)
    settleSerial += 1
    settleRequest = SidebarSettleRequest(open: open, serial: settleSerial)
  }

  /// After the animation, snaps the rendered progress to its end state without animation.
  private func settle() async {
    guard let request = settleRequest else { return }
    let remaining = playback.motion.remaining()
    if remaining > .zero { await Task.sleepUnlessCancelled(for: remaining) }
    // A drag that began meanwhile cleared the request, which cancelled this task.
    guard !Task.isCancelled, request == settleRequest, activeSidebarDragSource == nil else { return }
    var transaction = Transaction()
    transaction.disablesAnimations = true
    withTransaction(transaction) {
      renderedSidebarProgress = request.open ? 1 : 0
      playback.reset(open: request.open)
      sidebarStore.snap(open: request.open)
    }
    if !request.open {
      #if os(iOS)
        backdrop.clear()
        // Back at the screen's edge: UIKit took the leading margin away
        // while the page was moved (NavigationMarginRestore).
        NavigationMarginRestore.restore()
      #endif
      await keyboardCapture.release()
    }
  }

  /// Capture the page before the sidebar appears. UIKit supplies the
  /// keyboard separately because it renders outside the page window.
  private func capturePageIfNeeded() {
    #if os(iOS)
      // A quick reopen may arrive before the previous close settles. Never
      // recapture an overlay or replay its frozen page in a new gesture.
      guard playback.interaction == .page else {
        if playback.interaction == .locked && playback.motion.progress() < 0.01 { backdrop.clear() }
        return
      }
      backdrop.capture(appearance: colorScheme)
    #endif
  }

  /// Keeps the keyboard as a snapshot that slides away with the page, or,
  /// where that is not possible, dismisses it.
  private func holdKeyboard() {
    if !keyboardCapture.capture() { dismissKeyboard() }
  }

  /// Cancel a flick already in flight on either side of the transition.
  private func stopScrolling() {
    #if os(iOS)
      ScrollMotionStopper.stopAll()
    #endif
  }

  private func dismissKeyboard() {
    #if os(iOS)
      UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    #endif
  }

  #if os(iOS)
    /// Only the backdrop observes motion frames. Without a capture, blur
    /// the actual content so black areas stay black even during focus loss.
    private struct PageBackdrop: ViewModifier {
      let playback: SidebarPlayback
      let backdrop: SidebarBackdropCapture
      let keyboard: KeyboardFacade?
      @Environment(\.colorScheme) private var colorScheme

      func body(content: Content) -> some View {
        let visible = playback.interaction != .page
        let useLiveBlur = visible && backdrop.prepared == nil
        content
          .blur(radius: useLiveBlur ? 15 * playback.frame.leadingBlur : 0)
          .overlay {
            if visible, let page = backdrop.prepared {
              SidebarPageBlur(page: page, frame: playback.frame, pageBackground: Color(uiColor: .systemBackground))
                .id(backdrop.generation)
                .environment(\.colorScheme, backdrop.appearance)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
          }
          .overlay {
            // Keep the native snapshot above the opaque page, including
            // during the handoff back to the real keyboard after closing.
            if let keyboard {
              let frame = playback.frame
              let scheme = !backdrop.hasImage ? colorScheme : backdrop.appearance
              KeyboardSnapshotView(facade: keyboard)
                .id(ObjectIdentifier(keyboard))
                .frame(width: keyboard.frame.width, height: keyboard.frame.height)
                .blur(radius: (scheme == .dark ? 11 : 15) * frame.trailingBlur)
                .overlay {
                  if let leading = keyboard.leadingSnapshot {
                    KeyboardLeadingLayer(snapshot: leading)
                      .id(ObjectIdentifier(leading))
                      .blur(radius: 56 * frame.leadingBlur)
                      .mask(LinearGradient(colors: [.white, .white, .clear],
                        startPoint: .leading, endPoint: .trailing))
                  }
                }
                .colorMultiply(scheme == .dark ? Color(white: frame.transmission) : .white)
                .overlay {
                  if scheme == .dark {
                    LinearGradient(colors: [Color(.sRGB, white: 26.0 / 255), .clear],
                      startPoint: .leading, endPoint: UnitPoint(x: 0.6, y: 0.5))
                      .blendMode(.screen).opacity(frame.leadingBlur)
                  }
                }
                .compositingGroup()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .scaleEffect(frame.pageScale)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
          }
      }
    }
  #endif
}

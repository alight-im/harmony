import HarmonyClient
import HarmonyCore
import AlightUI
import SwiftUI

#if os(iOS)
  import UIKit
#endif

/// Harmony's window shell. The compact sidebar appears over the current
/// page and follows horizontal swipes. Wide iPad windows and the Mac show
/// the sidebar beside the page.
struct ExpandingSidebarShellView: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
  @Environment(\.colorScheme) private var colorScheme
  @Environment(AppModel.self) private var model
  @State private var sidebarStore = SidebarPresentationStore()
  @State private var dragStartProgress: CGFloat = 0
  @State private var activeSidebarDragSource: SidebarDragSource?
  @State private var renderedSidebarProgress: CGFloat = 0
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
  private let haptics = SidebarHapticsController()

  /// Where a sidebar drag started.
  private enum SidebarDragSource {
    case surface
    case openPan
  }

  var body: some View {
    GeometryReader { proxy in
      let geometry = SidebarGeometry(width: proxy.size.width)
      let pinned = Self.pinsSidebar(size: proxy.size)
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
    }
    .ignoresSafeArea()
    .coordinateSpace(name: "harmony.shell.window")
    .alightSurface(.sidebar)
    // Presented from the shell's root, never from the sidebar's own host,
    // so a sheet covers the sidebar and the page alike.
    .overlay { ShellPresentationHost(presentation: $presentation, navigate: navigate) }
    .environment(sidebarStore)
    .environment(\.openSidebar, OpenSidebarAction { openSidebar() })
    .environment(\.presentFromShell, PresentFromShellAction { presentation = $0 })
    .task(id: settleRequest) { await settle() }
    .task(id: pendingNavigation) { await commitNavigation() }
    // A finished reply taps wherever the person is, to tell them it is ready.
    .onChange(of: model.replyingConversations) { before, now in
      if !before.isSubset(of: now) { Haptics.tap(.soft) }
    }
  }

  // MARK: Shells

  private func compactShell(geometry: SidebarGeometry) -> some View {
    let progress = clampedRenderedSidebarProgress
    let sidebarActive = progress > SidebarInteractionPolicy.closedProgress
    return ZStack {
      mainSurface(sidebarActive: sidebarActive)
        .modifier(SidebarLayerMotion(progress: progress, layer: .conversation, reduceMotion: reduceMotion || reduceTransparency))
      sidebarBackdrop
        .modifier(SidebarLayerMotion(progress: progress, layer: .backdrop, reduceMotion: reduceMotion))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
      sidebarContent
        .modifier(SidebarLayerMotion(
          progress: progress, layer: .history(travel: min(72, geometry.openOffset * 0.18)),
          reduceMotion: reduceMotion
        ))
        .allowsHitTesting(sidebarStore.state == .open)
        .accessibilityHidden(sidebarStore.state != .open)
        .accessibilityAction(.escape) { closeSidebar() }
        .zIndex(1)
      #if os(iOS)
        SidebarOpenPanBridge(
          isEnabled: sidebarStore.isHorizontalGestureEnabled,
          shouldBegin: { shouldBeginSidebarOpenPan(velocity: $0) },
          onChanged: { handleSidebarOpenPanChanged($0, geometry: geometry) },
          onEnded: { handleSidebarOpenPanEnded($0, geometry: geometry) }
        )
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .zIndex(2)
        SidebarSurfacePanBridge(
          shouldBegin: { shouldBeginSurfacePan(velocity: $0) },
          onChanged: { handleSurfacePanChanged($0, geometry: geometry) },
          onEnded: { handleSurfacePanEnded($0, geometry: geometry) }
        )
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .zIndex(2)
      #endif
    }
    .alightSurface(.sidebar)
    .task { await keyboardCapture.watchKeyboard() }
    .onAppear { renderedSidebarProgress = sidebarStore.progress }
    .onChange(of: sidebarStore.progress) { _, progress in
      guard activeSidebarDragSource == nil, sidebarStore.state != .dragging else { return }
      withAnimation(Constants.sidebarAnimation) { renderedSidebarProgress = progress }
      scheduleSidebarSettle(open: progress >= 0.5)
    }
  }

  /// Dims the page, which blurs on its own beneath (``SidebarLayerMotion``),
  /// so the sidebar reads over it while the page's color still shows through.
  private var sidebarBackdrop: some View {
    Color.alightSidebar
      .opacity(reduceTransparency ? 1 : colorScheme == .dark ? 0.8 : 0.84)
      .ignoresSafeArea()
  }

  private var sidebarContent: some View {
    #if os(iOS)
      KeyboardFreeHost(bottomOverhang: SidebarLayerView.bottomOverhang) {
        compactSidebar
      }
      .ignoresSafeArea()
    #else
      compactSidebar
    #endif
  }

  private var compactSidebar: some View {
    SidebarLayerView(navigate: navigate, show: showBehindSidebar, onClose: closeSidebar)
      .frame(maxWidth: 560, maxHeight: .infinity)
      .frame(maxWidth: .infinity)
  }

  private func mainSurface(sidebarActive: Bool) -> some View {
    MainContentSurfaceView()
      .environment(\.isKeyboardHeld, isKeyboardHeld)
      .overlay(alignment: .bottom) { keyboardSnapshot }
      // Blocking hit testing on the page itself would resign its focused
      // editor, so the shield receives taps while the sidebar takes over.
      .scrollDisabled(sidebarActive)
      .accessibilityHidden(sidebarActive)
      .overlay {
        if sidebarActive {
          SidebarSurfaceShieldView { closeSidebar() }
        }
      }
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

  /// The held keyboard, drawn where the real one was behind the sidebar.
  @ViewBuilder private var keyboardSnapshot: some View {
    #if os(iOS)
      if let facade = keyboardCapture.facade {
        KeyboardSnapshotView(facade: facade)
          .frame(width: facade.frame.width, height: facade.frame.height)
          .allowsHitTesting(false)
          .accessibilityHidden(true)
      }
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
    haptics.sidebarRowSelected()
    if Platform.isTouchDevice && !sidebarIsPinned {
      keyboardCapture.drop()
      closeSidebar()
      pendingNavigation = navigation
    } else {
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
    case .tab(let tab):
      model.select(tab)
    case .page(let route):
      if route == .overview { model.mode = .chat }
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
    stopPageScrolling()
    withAnimation(Constants.sidebarAnimation) {
      renderedSidebarProgress = 1
      sidebarStore.open()
    }
    scheduleSidebarSettle(open: true)
    haptics.snappedOpen()
  }

  // MARK: Dragging

  private func handleSidebarOpenPanChanged(_ value: SidebarOpenPanValue, geometry: SidebarGeometry) {
    if activeSidebarDragSource == nil {
      guard sidebarStore.isHorizontalGestureEnabled,
        clampedRenderedSidebarProgress <= SidebarInteractionPolicy.closedProgress
      else { return }
      settleRequest = nil
      holdKeyboard()
      stopPageScrolling()
      activeSidebarDragSource = .openPan
      dragStartProgress = clampedRenderedSidebarProgress
      sidebarStore.beginDragging()
    }
    guard activeSidebarDragSource == .openPan else { return }
    updateRenderedSidebarProgress(translationWidth: value.translation.width, geometry: geometry)
  }

  private func handleSidebarOpenPanEnded(_ value: SidebarOpenPanValue, geometry: SidebarGeometry) {
    guard activeSidebarDragSource == .openPan else { return }
    activeSidebarDragSource = nil
    finishSidebarGesture(value, geometry: geometry)
  }

  /// Touches on a presented sheet never reach the pan (SidebarPanTouchFilter).
  private func shouldBeginSidebarOpenPan(velocity: CGSize) -> Bool {
    SidebarInteractionPolicy.shouldBeginOpenPan(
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
      settleRequest = nil
      activeSidebarDragSource = .surface
      dragStartProgress = clampedRenderedSidebarProgress
      sidebarStore.beginDragging()
    }
    guard activeSidebarDragSource == .surface else { return }
    updateRenderedSidebarProgress(translationWidth: value.translation.width, geometry: geometry)
  }

  private func handleSurfacePanEnded(_ value: SidebarOpenPanValue, geometry: SidebarGeometry) {
    guard activeSidebarDragSource == .surface else { return }
    activeSidebarDragSource = nil
    finishSidebarGesture(value, geometry: geometry)
  }

  private func closeSidebar() {
    #if os(iOS) && DEBUG
      FrameTimingLog.shared.begin("sidebar closing")
    #endif
    // A held keyboard comes back once the sidebar has closed.
    if !keyboardCapture.isHolding { dismissKeyboard() }
    withAnimation(Constants.sidebarAnimation) {
      renderedSidebarProgress = 0
      sidebarStore.close()
    }
    scheduleSidebarSettle(open: false)
    haptics.snappedClosed()
  }

  private func finishSidebarGesture(
    _ value: SidebarOpenPanValue, geometry: SidebarGeometry
  ) {
    let startedOpen = dragStartProgress >= 0.5
    let controller = SidebarGestureController(geometry: geometry)
    let shouldOpen = value.cancelled ? startedOpen : controller.shouldOpenSidebar(
      translationWidth: value.translation.width,
      predictedEndTranslationWidth: value.predictedEndTranslation.width,
      currentProgress: clampedRenderedSidebarProgress,
      startedOpen: startedOpen
    )
    #if os(iOS) && DEBUG
      if !shouldOpen { FrameTimingLog.shared.begin("sidebar closing") }
    #endif
    withAnimation(Constants.sidebarAnimation) {
      renderedSidebarProgress = shouldOpen ? 1 : 0
      sidebarStore.snap(open: shouldOpen)
    }
    if shouldOpen { holdKeyboard() }
    scheduleSidebarSettle(open: shouldOpen)
    shouldOpen ? haptics.snappedOpen() : haptics.snappedClosed()
  }

  private func updateRenderedSidebarProgress(translationWidth: CGFloat, geometry: SidebarGeometry) {
    let next = SidebarInteractionPolicy.progress(
      startProgress: dragStartProgress, translationWidth: translationWidth, openOffset: geometry.openOffset)
    renderedSidebarProgress = next
    if next >= SidebarGestureController(geometry: geometry).openThreshold {
      haptics.thresholdCrossed(.opening)
    }
    // No settle while dragging: holding a finger still mid-drag must never
    // snap the sidebar underneath it. Settling starts when a gesture ends or
    // a programmatic open or close happens.
  }

  // MARK: Settling

  private func scheduleSidebarSettle(open: Bool) {
    settleSerial += 1
    settleRequest = SidebarSettleRequest(open: open, serial: settleSerial)
  }

  /// After the animation, snaps the rendered progress to its end state without animation.
  private func settle() async {
    guard let request = settleRequest else { return }
    await Task.sleepUnlessCancelled(for: Constants.sidebarSettleDelay)
    // A drag that began meanwhile cleared the request, which cancelled this task.
    guard !Task.isCancelled, activeSidebarDragSource == nil else { return }
    var transaction = Transaction()
    transaction.disablesAnimations = true
    withTransaction(transaction) {
      renderedSidebarProgress = request.open ? 1 : 0
      sidebarStore.snap(open: request.open)
    }
    if !request.open {
      await keyboardCapture.release()
    }
  }

  /// Keeps the keyboard as a snapshot that slides away with the page, or,
  /// where that is not possible, dismisses it.
  private func holdKeyboard() {
    if !keyboardCapture.capture() { dismissKeyboard() }
  }

  /// Stops a scroll the page was already in when the sidebar starts to open.
  private func stopPageScrolling() {
    #if os(iOS)
      ScrollMotionStopper.stopAll()
    #endif
  }

  private func dismissKeyboard() {
    #if os(iOS)
      UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    #endif
  }
}

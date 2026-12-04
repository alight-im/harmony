import HarmonyClient
import HarmonyCore
import AlightUIOutsiderUI
import SwiftUI

#if os(iOS)
  import UIKit
#endif

/// The sidebar and the main surface: on an iPhone, or an iPad held upright,
/// the surface (and the tab bar with it) slides aside to open the sidebar; on
/// an iPad in landscape and on a Mac the sidebar stays beside it, like most
/// iPadOS apps, shown and hidden with the toolbar's sidebar button.
struct ExpandingSidebarShellView: View {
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
      let geometry = SidebarGeometry(width: proxy.size.width, maxCornerRadius: cornerRadius)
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
    .overlay {
      if presentation == .settings && !Platform.isPhone {
        SettingsView { presentation = nil }.alightSurface(.page)
      }
    }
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

  private var cornerRadius: CGFloat {
    #if os(iOS)
      if UIDevice.current.userInterfaceIdiom == .phone { return 55 }
    #endif
    return 34
  }

  // MARK: Shells

  private func compactShell(geometry: SidebarGeometry) -> some View {
    ZStack(alignment: .leading) {
      sidebarContent(geometry: geometry)
        .zIndex(0)
      mainSurface(geometry: geometry, progress: clampedRenderedSidebarProgress)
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
      #else
        if sidebarStore.progress <= 0.01 && sidebarStore.isHorizontalGestureEnabled {
          SidebarOpenEdgeHandleView { horizontalDragGesture(geometry: geometry) }
            .zIndex(2)
        }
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

  private func sidebarContent(geometry: SidebarGeometry) -> some View {
    #if os(iOS)
      // The page's keyboard can stay up, held transparent, behind the open
      // sidebar; the sidebar must not see it at all (``KeyboardFreeHost``).
      // The host reaches just past the window's bottom, so a held keyboard
      // never moves the list's soft edge (`SidebarLayerView.bottomOverhang`).
      KeyboardFreeHost(bottomOverhang: SidebarLayerView.bottomOverhang) {
        SidebarLayerView(navigate: navigate, show: showBehindSidebar)
      }
      .ignoresSafeArea()
      .frame(width: geometry.sidebarReadableWidth)
      .frame(maxHeight: .infinity)
      .alightSurface(.sidebar)
    #else
      SidebarLayerView(navigate: navigate, show: showBehindSidebar)
        .frame(width: geometry.sidebarReadableWidth)
        .frame(maxHeight: .infinity)
        .alightSurface(.sidebar)
    #endif
  }

  private func mainSurface(geometry: SidebarGeometry, progress: CGFloat) -> some View {
    MainContentSurfaceView()
      .environment(\.isKeyboardHeld, isKeyboardHeld)
      .overlay(alignment: .bottom) { keyboardSnapshot }
      // While the sidebar opens or is open, the shield below takes every
      // touch on the page and its scroll views are switched off. The page
      // keeps hit testing on: SwiftUI takes the focus away from a view that
      // stops taking input, which sent a held keyboard down.
      .scrollDisabled(progress > SidebarInteractionPolicy.closedProgress)
      .frame(width: geometry.width)
      .contentShape(Rectangle())
      // Inside the offset and scale, so the shield covers the moved page
      // only and leaves the sidebar beside it free to touch.
      .overlay {
        // A light gray veil that deepens as the sidebar opens, so the page
        // reads as set aside and its edge shows against the sidebar.
        Color.gray.opacity(0.22 * progress)
          .allowsHitTesting(false)
          .accessibilityHidden(true)
      }
      .overlay {
        if progress > SidebarInteractionPolicy.closedProgress {
          SidebarSurfaceShieldView { closeSidebar() }
        }
      }
      .clipShape(
        UnevenRoundedRectangle(
          topLeadingRadius: geometry.mainSurfaceCornerRadius(progress: progress),
          bottomLeadingRadius: geometry.mainSurfaceCornerRadius(progress: progress),
          bottomTrailingRadius: 0,
          topTrailingRadius: 0,
          style: .continuous
        )
      )
      // Slides only, never scales: the composer's row stays at the height the
      // sidebar's buttons line up with. Moving the page moves its UIKit
      // hosts too, which costs the bars their leading margin until the
      // sidebar settles closed (NavigationMarginRestore).
      .offset(x: geometry.mainSurfaceOffset(progress: progress))
      .shadow(
        color: .black.opacity(geometry.shadowOpacity(progress: progress)),
        radius: geometry.shadowRadius(progress: progress),
        x: -8 * progress,
        y: 0
      )
      #if os(macOS)
        .modifier(
          SidebarDragGestureModifier(
            isEnabled: true,
            mask: progress > 0.01 ? .all : .gesture,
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

  /// The held keyboard, drawn where the real one was, so it moves with the page.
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
    stopPageScrolling()
    withAnimation(Constants.sidebarAnimation) {
      renderedSidebarProgress = 1
      sidebarStore.open()
    }
    scheduleSidebarSettle(open: true)
    haptics.snappedOpen()
  }

  // MARK: Dragging

  private func horizontalDragGesture(geometry: SidebarGeometry) -> some Gesture {
    DragGesture(minimumDistance: 12, coordinateSpace: .local)
      .onChanged { value in
        if activeSidebarDragSource == nil {
          guard shouldBeginSidebarDrag(value) else { return }
          settleRequest = nil
          activeSidebarDragSource = .surface
          if clampedRenderedSidebarProgress <= SidebarInteractionPolicy.closedProgress { stopPageScrolling() }
          dragStartProgress = clampedRenderedSidebarProgress
          sidebarStore.beginDragging()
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
    finishSidebarGesture(
      translationWidth: value.translation.width,
      predictedEndTranslationWidth: value.predictedEndTranslation.width,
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
    finishSidebarGesture(
      translationWidth: value.translation.width,
      predictedEndTranslationWidth: value.predictedEndTranslation.width,
      geometry: geometry
    )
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
    translationWidth: CGFloat, predictedEndTranslationWidth: CGFloat, geometry: SidebarGeometry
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
      #if os(iOS)
        // Back at the screen's edge: UIKit took the leading margin away
        // while the page was moved (NavigationMarginRestore).
        NavigationMarginRestore.restore()
      #endif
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

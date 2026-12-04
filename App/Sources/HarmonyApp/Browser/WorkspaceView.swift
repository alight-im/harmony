import AlightUIOutsiderUI
import HarmonyCore
import SwiftUI

/// The signed-in window. Touch and trackpad swipes belong to the sidebar, leaving page history gestures alone.
struct WorkspaceView: View {
  @State private var browser: BrowserStore
  @Environment(\.scenePhase) private var phase
  @Environment(\.showBanner) private var banner
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  init(model: AppModel, account: String) {
    _browser = State(initialValue: BrowserStore(connection: model.connection, minter: model.minter, account: account))
  }

  private var motion: AnyTransition {
    reduceMotion ? .identity : .push(from: browser.movingForward ? .trailing : .leading)
  }

  var body: some View {
    if Platform.isPhone {
      ShellView()
    } else {
      ZStack {
        if let space = browser.space {
          NavigationSplitView {
            LibrarySidebar(space: space)
              .id(space.id)
              .transition(motion)
              .navigationSplitViewColumnWidth(min: 218, ideal: 268, max: 420)
          } detail: {
            TabSurface(space: space)
          }
          .navigationSplitViewStyle(.balanced)
          .transition(motion)
        } else if browser.selection == .ai {
          ShellView().transition(motion)
        } else {
          VStack(spacing: 16) {
            ProgressView("Opening browser…")
            Button("Open HarmonyAI") { browser.switchSpace(.ai) }
          }
        }
      }
      .clipped()
      .environment(browser)
      .modifier(AgentControls(browser: browser))
      .animation(reduceMotion ? nil : .snappy, value: browser.selection)
      .background {
        Group {
          Button("Previous Space") { browser.cycle(-1) }.keyboardShortcut(.leftArrow, modifiers: [.command, .option])
          Button("Next Space") { browser.cycle(1) }.keyboardShortcut(.rightArrow, modifiers: [.command, .option])
        }
        .opacity(0).accessibilityHidden(true)
      }
      .task { await browser.run() }
      .task(id: phase) {
        guard phase == .active else { return }
        do {
          while !Task.isCancelled {
            browser.touch()
            browser.archiveInactive()
            try await Task.sleep(for: .seconds(60))
          }
        } catch { browser.report(error) }
      }
      .onChange(of: browser.failure) { _, value in
        if let value { banner(.error(value)); browser.failure = nil }
      }
    }
  }
}

/// Direct access to every space, including HarmonyAI, in the same order as swiping.
struct SpaceSwitcher: View {
  let browser: BrowserStore
  var body: some View {
    ScrollView(.horizontal) {
      HStack(spacing: 4) {
        ForEach(BrowserStripItem.items(browser.library)) { item in
          let space = record(item)
          Button { browser.switchSpace(item) } label: {
            Label(space?.name ?? "HarmonyAI", systemImage: space?.icon ?? "bubble.left.and.bubble.right")
              .labelStyle(.iconOnly)
              .frame(minWidth: 44, minHeight: 44)
              .background(browser.selection == item ? Color.primary.opacity(0.1) : .clear, in: Capsule())
          }
          .buttonStyle(.plain)
          .accessibilityAddTraits(browser.selection == item ? .isSelected : [])
          .help(space?.name ?? "HarmonyAI")
        }
      }
    }
    .scrollIndicators(.hidden)
    .fixedSize(horizontal: false, vertical: true)
    .padding(.horizontal, 12)
  }

  private func record(_ item: BrowserStripItem) -> BrowserEntry.Space? {
    guard case .space(let id) = item else { return nil }
    return browser.library.spaces[id]
  }
}

extension View {
  /// A horizontal pan on the sidebar changes space. Vertical list scrolling passes through.
  func switchesSpaces(_ browser: BrowserStore?) -> some View {
    #if os(iOS)
    let target = gesture(SpacePan(browser: browser))
    #else
    let target = self
    #endif
    return target.simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { value in
      let delta = value.predictedEndTranslation
      guard abs(delta.width) > 85, abs(delta.width) > 1.6 * abs(delta.height) else { return }
      browser?.cycle(delta.width < 0 ? 1 : -1)
    }, isEnabled: browser != nil)
  }
}

#if os(iOS)
import UIKit

/// A trackpad delivers continuous scroll events instead of a drag on iPadOS.
private struct SpacePan: UIGestureRecognizerRepresentable {
  let browser: BrowserStore?

  func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
    let recognizer = UIPanGestureRecognizer()
    recognizer.allowedScrollTypesMask = .continuous
    recognizer.allowedTouchTypes = []
    recognizer.delegate = context.coordinator
    return recognizer
  }

  func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
    guard recognizer.state == .ended else { return }
    let distance = recognizer.translation(in: recognizer.view)
    let velocity = recognizer.velocity(in: recognizer.view)
    let projected = distance.x + velocity.x * 0.1
    guard abs(projected) > 85, abs(distance.x) > 1.6 * abs(distance.y) else { return }
    browser?.cycle(projected < 0 ? 1 : -1)
  }

  func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

  @MainActor final class Coordinator: NSObject, UIGestureRecognizerDelegate {
    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
      guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
      let velocity = pan.velocity(in: pan.view)
      return abs(velocity.x) > 1.6 * abs(velocity.y)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
      shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool { true }
  }
}
#endif

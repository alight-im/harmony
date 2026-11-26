import Foundation
import Observation

/// Whether the sidebar is open, and how far, for the shell and for screens
/// that must pause the sidebar's swipe (a presented model picker, say).
///
/// The shell puts it in the environment.
@MainActor
@Observable
final class SidebarPresentationStore {
  private(set) var state: SidebarPresentationState = .closed
  private(set) var progress: CGFloat = 0
  private var gestureDisableCount = 0

  var isOpen: Bool { state == .open }
  /// Whether the horizontal swipe may open the sidebar.
  var isHorizontalGestureEnabled: Bool { gestureDisableCount == 0 }

  func open() {
    state = .open
    progress = 1
  }

  func close() {
    state = .closed
    progress = 0
  }

  func toggle() {
    isOpen ? close() : open()
  }

  func beginDragging() {
    state = .dragging
  }

  func updateDragProgress(_ progress: CGFloat) {
    state = .dragging
    self.progress = min(max(progress, 0), 1)
  }

  func snap(open: Bool) {
    open ? self.open() : self.close()
  }

  /// Turns the swipe off; every call needs a matching ``enableHorizontalGesture()``.
  func disableHorizontalGesture() {
    gestureDisableCount += 1
  }

  func enableHorizontalGesture() {
    gestureDisableCount = max(gestureDisableCount - 1, 0)
  }
}

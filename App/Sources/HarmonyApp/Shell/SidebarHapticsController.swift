import Foundation

#if os(iOS)
  import UIKit
#endif

/// The haptic taps of the sidebar's gestures; a no-op off iOS and with Haptics off.
@MainActor
final class SidebarHapticsController {
  /// Which way a drag crossed the open threshold.
  enum ThresholdDirection {
    case opening
    case closing
  }

  #if os(iOS)
    private let lightImpact = UIImpactFeedbackGenerator(style: .light)
    private let softImpact = UIImpactFeedbackGenerator(style: .soft)
    private let selection = UISelectionFeedbackGenerator()
  #endif

  private var lastThresholdDirection: ThresholdDirection?

  func prepare() {
    #if os(iOS)
      guard Haptics.isEnabled else { return }
      lightImpact.prepare()
      softImpact.prepare()
      selection.prepare()
    #endif
  }

  func openingStarted() {
    #if os(iOS)
      guard Haptics.isEnabled else { return }
      lightImpact.impactOccurred()
    #endif
  }

  func thresholdCrossed(_ direction: ThresholdDirection) {
    guard lastThresholdDirection != direction else { return }
    lastThresholdDirection = direction
    #if os(iOS)
      guard Haptics.isEnabled else { return }
      selection.selectionChanged()
    #endif
  }

  func snappedOpen() {
    lastThresholdDirection = nil
    #if os(iOS)
      guard Haptics.isEnabled else { return }
      softImpact.impactOccurred()
    #endif
  }

  func snappedClosed() {
    lastThresholdDirection = nil
    #if os(iOS)
      guard Haptics.isEnabled else { return }
      softImpact.impactOccurred()
    #endif
  }

  func sidebarRowSelected() {
    #if os(iOS)
      guard Haptics.isEnabled else { return }
      selection.selectionChanged()
    #endif
  }
}

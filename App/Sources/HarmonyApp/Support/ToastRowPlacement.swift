import HarmonyCore
import HarmonyClient
import HarmonyUI
import SwiftUI

extension View {
  /// Puts this toast, or this stack of toasts, with its top on the
  /// toolbar's button row (``ToastBanner/topSpacing(in:)``), measured from
  /// the window's top edge whatever safe area its container keeps. Apply it
  /// to a view aligned to the top of its container; a toast taller than one
  /// line keeps its top there and grows downward.
  func toastRowPlacement() -> some View {
    modifier(ToastRowPlacement())
  }
}

extension ToastBanner {
  /// How far down the window a toast's top sits, from the window's top edge
  /// (``SwiftUI/View/toastRowPlacement()`` applies it). On a phone it is the
  /// top of the toolbar's button row: the row the toolbar's buttons
  /// reported while that reading lies under the current status bar, or else
  /// the navigation bar's usual row under it. A little in on the Mac.
  ///
  /// A reading of zero (a window not laid out yet) is no reading: the
  /// remembered row (``DockedComposerMetrics/rememberedToolbarRow``) stands
  /// in, so a banner never jumps under the status bar.
  @MainActor static func topSpacing(in metrics: DockedComposerMetrics, topInset: CGFloat? = nil) -> CGFloat {
    if Platform.isMac { return 12 }
    let remembered = metrics.rememberedToolbarRow
    let inset = [topInset, metrics.resolvedTopInset, remembered?.topInset].compactMap { $0 }.first { $0 > 0 } ?? 0
    let center = metrics.toolbarRowCenter(below: inset)
      ?? remembered.flatMap { $0.topInset == inset ? $0.center : nil }
      ?? inset + DockedComposerMetrics.toolbarRowOffset
    return center - height / 2
  }
}

/// The one place every toast and banner takes its height on the screen.
///
/// ``ToastBanner/topSpacing(in:)`` is a distance from the window's top, so
/// the toast must be laid out from the window's top too: the padded view
/// ignores the safe area, or a container that keeps the status bar's (or
/// the keyboard's) inset would move it by that much.
private struct ToastRowPlacement: ViewModifier {
  @Environment(DockedComposerMetrics.self) private var metrics
  /// The top safe area of the window the toast is drawn in, when it read
  /// it itself (the toast window does): never a value another view
  /// reported, which can be stale.
  @Environment(\.toastWindowTopInset) private var windowTopInset

  func body(content: Content) -> some View {
    content
      .padding(.top, ToastBanner.topSpacing(in: metrics, topInset: windowTopInset))
      .ignoresSafeArea(edges: .top)
  }
}

extension EnvironmentValues {
  /// The top safe area of the toast's own window, read by that window.
  @Entry var toastWindowTopInset: CGFloat? = nil
}

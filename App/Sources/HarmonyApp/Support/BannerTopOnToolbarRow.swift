import AlightUIOutsiderUI
import SwiftUI

extension AlightBannerTop {
  /// Harmony's banners on the toolbar's button row as `metrics` measured it:
  /// the row the toolbar's buttons reported while that reading lies under
  /// the current status bar, or else the navigation bar's usual row under
  /// it. A little in on the Mac.
  ///
  /// A reading of zero (a window not laid out yet) is no reading: the
  /// remembered row (``DockedComposerMetrics/rememberedToolbarRow``) stands
  /// in, so a banner never jumps under the status bar.
  static func toolbarRow(_ metrics: DockedComposerMetrics) -> AlightBannerTop {
    .measured { windowTopInset in
      if Platform.isMac { return 12 }
      let remembered = metrics.rememberedToolbarRow
      let inset =
        [windowTopInset, metrics.resolvedTopInset, remembered?.topInset].compactMap { $0 }.first { $0 > 0 } ?? 0
      let center =
        metrics.toolbarRowCenter(below: inset)
        ?? remembered.flatMap { $0.topInset == inset ? $0.center : nil }
        ?? inset + DockedComposerMetrics.toolbarRowOffset
      return center - AlightBannerCard.height / 2
    }
  }
}

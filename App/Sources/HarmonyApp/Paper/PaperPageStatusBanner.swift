import AlightUI
import HarmonyClient
import Foundation
import HarmonyCore
import HarmonyUI
import SwiftUI

/// The banners of an open page: deleted elsewhere, or a failed save
/// (PAPER.md, Saving and changes from elsewhere), in the app's one banner
/// system (``SwiftUI/View/stateBanner(_:systemImage:actions:)``), never
/// drawn over the page. A change made elsewhere is merged, never shown
/// here. Draws nothing itself.
struct PaperPageStatusBanner: View {
  let document: PaperDocument

  var body: some View {
    Color.clear
      .frame(width: 0, height: 0)
      .accessibilityHidden(true)
      .stateBanner(document.isDeleted ? "This page was deleted." : nil, systemImage: "trash")
      .errorBanner(document.failure.map { "Couldn't save the page: \($0)" })
  }
}

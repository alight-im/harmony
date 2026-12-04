import AlightUIOutsiderUI
import Foundation
import HarmonyClient
import HarmonyCore
import SwiftUI

/// Paper's icon in a chat's toolbar once an agent there used the pages; it
/// opens Paper in a sheet at the page the agent last touched (PAPER.md,
/// Paper in chats).
struct PaperChatButton: View {
  let activity: PaperChatActivity
  @Binding var isPresented: Bool

  var body: some View {
    Button {
      isPresented = true
    } label: {
      Image(systemName: "doc.richtext.fill")
        .font(.system(size: 13, weight: .semibold))
        .foregroundStyle(.white)
        .frame(width: 28, height: 28)
        .alightSurface { Circle().fill(Color.orange.gradient) }
    }
    .buttonStyle(.plain)
    .accessibilityLabel("Paper")
    .accessibilityHint("Shows the page the agent used")
  }
}

/// A chat's Paper: where its sheet is, kept while the chat is on screen,
/// and moved to the page the agent touched when it touches another.
@MainActor
@Observable
final class PaperChatSession {
  let navigation = PaperNavigation()
  var isPresented = false
  /// The tool call whose page the sheet last went to.
  private var shownCall: String?

  /// Shows the page of `activity` the next time the sheet opens, when the
  /// agent touched a page since the sheet last went to one.
  func follow(_ activity: PaperChatActivity, library: PaperLibrary) {
    guard activity.call != shownCall else { return }
    shownCall = activity.call
    guard let page = activity.page, library.page(page) != nil else { return }
    navigation.show(page, ancestors: library.ancestors(of: page).map(\.page))
  }
}

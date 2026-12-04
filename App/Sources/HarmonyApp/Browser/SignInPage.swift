import Foundation
import HarmonyCore
import SwiftUI

/// A temporary page with no tab identity in the browser library.
@MainActor
struct SignInPage: View, Identifiable {
  nonisolated let id = UUID()
  let site: String
  let page: BrowserTabController
  let finish: (Bool) -> Void

  init?(tab: BrowserEntry.Tab, space: BrowserEntry.Space, account: String, finish: @escaping (Bool) -> Void) {
    guard tab.placement.belongs(to: space), let url = URL(string: tab.url),
          let host = BrowserTabController.loginHost(url) else { return nil }
    site = host
    page = BrowserTabController(tab: id.uuidString, initialURL: tab.url, profile: space.profile,
      dataStore: SessionStore.dataStore(account: account, profile: space.profile), signInHost: host)
    self.finish = finish
  }

  var body: some View {
    BrowserWebView(controller: page)
      .navigationTitle(site)
      .overlay {
        if let failure = page.failure {
          ContentUnavailableView("Sign-In Unavailable", systemImage: "lock.trianglebadge.exclamationmark",
            description: Text(failure)).background(.background)
        }
      }
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { finish(false) } }
        ToolbarItem(placement: .confirmationAction) {
          Button("Return to Tab") { finish(true) }.disabled(page.isLoading || page.failure != nil)
        }
      }
      .onDisappear { page.detach() }
      .privacySensitive()
  }
}

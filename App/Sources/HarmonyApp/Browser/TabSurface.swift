import AlightUIOutsiderUI
import Foundation
import HarmonyCore
import SwiftUI

/// The horizontal strip and sidebar share selection and one live renderer per tab.
struct TabSurface: View {
  let space: BrowserEntry.Space
  @Environment(BrowserStore.self) private var browser
  @State private var address = ""
  @FocusState private var editing: Bool

  var body: some View {
    let tab = browser.current(space)
    let renderer = tab.flatMap { BrowserAddress.internalPage($0.url) ? nil : browser.controller($0, in: space) }
    VStack(spacing: 0) {
      strip(tab)
      Divider()
      content(tab, renderer)
        .id(tab?.id)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    .alightSurface(.page)
    .toolbar {
      ToolbarItemGroup(placement: .navigation) {
        Button("Back", systemImage: "chevron.left") { renderer?.goBack() }
          .disabled(renderer?.canGoBack != true).keyboardShortcut("[")
        Button("Forward", systemImage: "chevron.right") { renderer?.goForward() }
          .disabled(renderer?.canGoForward != true).keyboardShortcut("]")
        Button("Reload", systemImage: "arrow.clockwise") { renderer?.reload() }
          .disabled(renderer == nil).keyboardShortcut("r")
      }
      ToolbarItem(placement: .principal) {
        TextField("Search or enter an address", text: $address)
          .textFieldStyle(.roundedBorder)
          .autocorrectionDisabled()
          #if os(iOS)
          .textInputAutocapitalization(.never).keyboardType(.webSearch).submitLabel(.go)
          #endif
          .focused($editing)
          .frame(minWidth: 110, idealWidth: 560, maxWidth: .infinity)
          .onSubmit {
            guard let url = BrowserAddress.resolve(address) else {
              browser.failure = "Enter a web address or a search."
              return
            }
            editing = false
            if let tab { browser.navigate(tab.id, to: url) } else { browser.open(url, in: space) }
          }
      }
      ToolbarItemGroup(placement: .primaryAction) {
        if let tab, let url = URL(string: tab.url), BrowserTabController.loginHost(url) != nil {
          Button("Sign In with Passwords", systemImage: "key") {
            browser.fullAccess = false
            browser.personalSignIn = SignInPage(tab: tab, space: space, account: browser.account) { [weak browser] accepted in
              guard let browser else { return }
              browser.personalSignIn = nil
              if accepted, browser.space?.profile == space.profile, browser.library.tabs[tab.id]?.url == tab.url {
                renderer?.reload()
              }
            }
          }
        }
        Button("New Tab", systemImage: "plus") { browser.open(in: space) }
      }
    }
    .background {
      Group {
        Button("Open Location") { editing = true }.keyboardShortcut("l")
        Button("Close Tab") { if let tab { browser.close(tab) } }.keyboardShortcut("w")
      }.opacity(0).accessibilityHidden(true)
    }
    .sheet(item: Binding(get: { browser.personalSignIn }, set: { browser.personalSignIn = $0 })) { page in
      NavigationStack { page }.interactiveDismissDisabled()
    }
    .onChange(of: space.profile) { _, _ in browser.personalSignIn = nil }
    .onChange(of: tab?.id, initial: true) { _, _ in editing = false; address = field(tab) }
    .onChange(of: tab?.url, initial: true) { _, _ in
      if !editing { address = field(tab) }
      if let tab { renderer?.synchronize(tab.url) }
    }
    .onChange(of: renderer?.failure) { _, failure in if let failure { browser.failure = failure } }
  }

  private func field(_ tab: BrowserEntry.Tab?) -> String {
    guard let tab, tab.url != BrowserAddress.start else { return "" }
    return tab.url
  }

  private func strip(_ selected: BrowserEntry.Tab?) -> some View {
    ScrollViewReader { reader in
      ScrollView(.horizontal) {
        LazyHStack(spacing: 2) {
          ForEach(browser.library.visible(in: space)) { tab in
            TabRow(tab: tab, space: space, compact: true)
              .frame(width: 184).id(tab.id)
          }
        }
        .padding(.horizontal, 8)
      }
      .scrollIndicators(.hidden)
      .frame(height: 46)
      .onChange(of: selected?.id, initial: true) { _, id in if let id { reader.scrollTo(id) } }
    }
  }

  @ViewBuilder private func content(_ tab: BrowserEntry.Tab?, _ renderer: (any PageRenderer)?) -> some View {
    if let tab, tab.url == BrowserAddress.settings {
      SettingsView { browser.close(tab) }
    } else if tab?.url == BrowserAddress.archive {
      ArchivePage()
    } else if let renderer {
      if renderer.failure != nil {
        Button("Reload Page", systemImage: "arrow.clockwise", action: renderer.reload)
      } else {
        BrowserWebView(controller: renderer)
          .id(ObjectIdentifier(renderer))
          .overlay(alignment: .top) {
            if renderer.isLoading { ProgressView().progressViewStyle(.linear) }
          }
      }
    } else {
      StartPage(space: space, tab: tab)
    }
  }
}

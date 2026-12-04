import AlightUIOutsiderUI
import CairnAPIExternalFramework
import Foundation
import SwiftUI

/// Opens the user's Cairn server in Harmony's browser, including its repository statistics.
struct CairnRepositoriesView: View {
  @Environment(\.showBanner) private var showBanner
  @State private var address = ""
  @State private var controller: BrowserTabController?
  @State private var checkedConfiguration = false

  var body: some View {
    Group {
      if let controller {
        BrowserWebView(controller: controller)
          .onChange(of: controller.failure) { _, failure in
            if let failure { showBanner(.error("Couldn't open Cairn: \(failure)")) }
          }
      } else {
        Form {
          Section {
            TextField("Server address", text: $address)
              .autocorrectionDisabled()
              .onSubmit(open)
            Button("Open Cairn", action: open)
          } footer: {
            Text("Enter the address of your Cairn server to browse its repositories and statistics.")
          }
        }
      }
    }
    .navigationTitle("Cairn")
    .toolbar {
      if let controller {
        ToolbarItemGroup {
          Button("Previous Page", systemImage: "chevron.left", action: controller.goBack)
            .disabled(!controller.canGoBack)
          Button("Reload", systemImage: "arrow.clockwise", action: controller.reload)
          Button("Change server", systemImage: "server.rack") { self.controller = nil }
        }
      }
    }
    .task {
      guard !checkedConfiguration else { return }
      checkedConfiguration = true
      address = ClientConfig.load().server.split(separator: ",").first.map(String.init) ?? ""
      if !address.isEmpty { open() }
    }
  }

  private func open() {
    guard let url = CairnServerAddress.url(from: address) else {
      showBanner(.error("Couldn't open Cairn: enter a valid HTTP or HTTPS server address."))
      return
    }
    controller = BrowserTabController(tab: "cairn-repositories", initialURL: url.absoluteString)
  }
}


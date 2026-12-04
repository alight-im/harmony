import AlightUIOutsiderUI
import Foundation
import HarmonyClient
import HarmonyCore
import SwiftUI

/// A web search or the first message of a real Harmony conversation.
struct StartPage: View {
  let space: BrowserEntry.Space
  let tab: BrowserEntry.Tab?
  @Environment(BrowserStore.self) private var browser
  @Environment(AppModel.self) private var app
  @State private var ask = false
  @State private var text = ""
  @State private var context: BrowserEntry.Tab?
  @State private var conversation: ConversationModel?
  @State private var sending: String?
  @FocusState private var focused: Bool

  var body: some View {
    VStack(spacing: 14) {
      Label(space.name, systemImage: space.icon)
        .font(.title2.weight(.medium)).foregroundStyle(.secondary)
      Picker("New tab action", selection: $ask) {
        Text("Search").tag(false)
        Text("Ask Harmony").tag(true)
      }
      .pickerStyle(.segmented).frame(maxWidth: 310)
      HStack {
        TextField(ask ? "Ask Harmony" : "Search or enter an address", text: $text)
          .textFieldStyle(.plain)
          .focused($focused)
          .onSubmit(submit)
          #if os(iOS)
          .textInputAutocapitalization(.never)
          #endif
        if sending == nil {
          Button("Submit", systemImage: "arrow.up", action: submit)
            .labelStyle(.iconOnly).buttonStyle(.borderedProminent).buttonBorderShape(.circle)
            .disabled(trimmed.isEmpty)
        } else { ProgressView() }
      }
      .padding(.horizontal, 18).padding(.vertical, 12)
      .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22))
      if ask, let conversation {
        HStack {
          Menu {
            ForEach(browser.library.visible(in: space).filter { !BrowserAddress.internalPage($0.url) }) { page in
              Button(page.title) { context = page }
            }
            if context != nil { Button("Remove Tab", role: .destructive) { context = nil } }
          } label: { Label(context?.title ?? "Add Tab Link", systemImage: "link").lineLimit(1) }
          .disabled(context == nil && !browser.library.visible(in: space).contains { !BrowserAddress.internalPage($0.url) })
          Spacer()
          ModelPickerChip(model: conversation)
        }
      }
    }
    .frame(maxWidth: 680)
    .padding(24)
    .disabled(sending != nil)
    .onAppear {
      if conversation == nil {
        conversation = ConversationModel(id: app.minter.id(), connection: app.connection, files: app.files, minter: app.minter)
      }
      focused = true
    }
    .task(id: sending) {
      guard let sending, let conversation else { return }
      defer { self.sending = nil }
      conversation.newDevice = app.workDevice
      conversation.newFolder = app.newConversationFolder
      let choice = ModelChoice(conversation: conversation, app: app).selection
      conversation.modelRoute = choice.route
      conversation.thinking = choice.thinking
      guard await conversation.send(sending) else {
        if let error = conversation.failure { browser.report(error) }
        return
      }
      app.show(conversation: conversation.id, project: nil, kind: .chat)
      browser.switchSpace(.ai)
    }
  }

  private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

  private func submit() {
    guard !trimmed.isEmpty, sending == nil else { return }
    if ask {
      sending = trimmed + (context.map { "\n\n\($0.url)" } ?? "")
    } else if let url = BrowserAddress.resolve(trimmed) {
      if let tab { browser.navigate(tab.id, to: url) } else { browser.open(url, in: space) }
    } else { browser.failure = "Enter a web address or a search." }
  }
}

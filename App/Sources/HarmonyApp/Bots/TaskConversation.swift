import AlightUIOutsiderUI
import Foundation
import HarmonyClient
import HarmonyCore
import SwiftUI

/// A task retains its own message branch and never navigates into the user's Chat list.
struct TaskConversation: View {
  let id: String
  @Environment(AppModel.self) private var app
  @State private var model: ConversationModel
  @State private var task: BotTask?
  @State private var editor: TaskEditor.Mode?
  @State private var failure: String?
  @State private var reply: ChatMessage?
  @FocusState private var focused: Bool
  @FocusState private var draftFocused: Bool

  init(id: String, app: AppModel) {
    self.id = id
    _model = State(initialValue: ConversationModel(id: BotRecord.conversationID(for: id),
      connection: app.connection, files: app.files, minter: app.minter))
  }

  var body: some View {
    GeometryReader { proxy in
      let width = min(max(1, proxy.size.width - 44), 720)
      VStack(spacing: 0) {
        if let next = task?.nextRun {
          let date = Date(timeIntervalSince1970: Double(next) / 1000)
          Text("Next run \(date.formatted(date: .abbreviated, time: .shortened))")
            .font(.footnote).foregroundStyle(.secondary)
        }
        Transcript(model: model, width: width, topInset: 16) { message in
          draftFocused = false
          reply = message
        }
        if task?.bot.enabled == false {
          Button("Edit Paused Task") { if let task { editor = .agent(task) } }.padding()
        } else if let task {
          if let reply {
            HStack {
              Text(reply.text).lineLimit(1).foregroundStyle(.secondary)
              Spacer()
              Button("Cancel Reply", systemImage: "xmark.circle.fill") { self.reply = nil }
                .labelStyle(.iconOnly)
            }.font(.subheadline).padding(10)
          }
          ZStack {
            MessageField(model: model, name: task.bot.name, reply: nil,
                         active: reply == nil && editor == nil, focused: $draftFocused)
              .opacity(reply == nil ? 1 : 0)
              .allowsHitTesting(reply == nil)
              .accessibilityHidden(reply != nil)
              .frame(height: reply == nil ? nil : 0).clipped()
            if let reply {
              MessageField(model: model, name: task.bot.name, reply: reply, active: editor == nil,
                           sent: { self.reply = nil }, focused: $focused)
                .id(reply.id)
                .task { focused = true }
            }
          }
          .padding(.bottom, 8)
        }
      }
      .frame(width: width).frame(maxWidth: .infinity)
    }
    .navigationTitle(task?.bot.name ?? "")
    #if os(iOS)
      .toolbar(.visible, for: .navigationBar)
      .navigationBarTitleDisplayMode(.inline)
    #endif
    .toolbar {
      if let task {
        ToolbarItem(placement: .primaryAction) {
          Menu {
            Button("Edit Task", systemImage: "pencil") { editor = .agent(task) }
            Button("Schedule", systemImage: "clock") { editor = .schedule(task) }
          } label: { Label("Task settings", systemImage: "ellipsis") }
        }
      }
    }
    .sheet(item: $editor) { mode in TaskEditor(mode: mode) { updated in
      if !updated.enabled { focused = false; reply = nil }
    } }
    .errorBanner(failure ?? model.failure.map { String(describing: $0) } ?? model.replyFailure)
    .task { await model.run() }
    .task(id: id) {
      do {
        for try await snapshot in app.connection.botStatus(id) {
          task = snapshot.value
          if snapshot.isSynced && task == nil { failure = "The task is no longer available." }
        }
      } catch is CancellationError {
        return
      } catch { failure = "Couldn’t load the task. \(error)" }
    }
  }
}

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
  @State private var sending = false

  init(id: String, app: AppModel) {
    self.id = id
    _model = State(initialValue: ConversationModel(id: BotRecord.conversationID(for: id),
      connection: app.connection, files: app.files, minter: app.minter))
  }

  var body: some View {
    BotThreadLayout(
      model: model, name: task?.bot.name ?? "Bot", reply: reply, enabled: task?.bot.enabled == true,
      sending: $sending, onAccepted: { reply = nil }
    ) { width in
      VStack(spacing: 0) {
        if let next = task?.nextRun {
          let date = Date(timeIntervalSince1970: Double(next) / 1000)
          Text("Next run \(date.formatted(date: .abbreviated, time: .shortened))")
            .font(.footnote).foregroundStyle(.secondary)
        }
        Transcript(model: model, width: width, topInset: 16) { message in
          guard !sending, task?.bot.enabled == true else { return }
          reply = message
        }
        if task?.bot.enabled == false {
          Button("Edit Paused Task") { if let task { editor = .agent(task) } }.padding()
        } else if let reply {
          HStack {
            Text(reply.text).lineLimit(1).foregroundStyle(.secondary)
            Spacer()
            Button("Cancel Reply", systemImage: "xmark.circle.fill") { self.reply = nil }
              .labelStyle(.iconOnly).font(.title3.weight(.medium)).tint(Color.primary)
              .frame(width: AlightMetrics.minimumTapTarget, height: AlightMetrics.minimumTapTarget)
              .disabled(sending)
          }.font(.subheadline).padding(10)
        }
      }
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
      if !updated.enabled { reply = nil }
    } }
    .errorBanner(failure)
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

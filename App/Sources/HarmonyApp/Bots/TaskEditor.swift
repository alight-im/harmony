import AlightUIOutsiderUI
import Foundation
import HarmonyClient
import HarmonyCore
import SwiftUI

/// Editing a definition never runs it. Creating a task starts one turn
/// immediately, with any additional runs controlled by the schedule.
struct TaskEditor: View {
  enum Mode: Identifiable {
    case profile(BotRecord?)
    case create
    case agent(BotTask)
    case schedule(BotTask)

    var id: String {
      switch self {
      case .profile: "profile"
      case .create: "new"
      case .agent(let task): "edit." + task.id
      case .schedule(let task): "schedule." + task.id
      }
    }

    var record: BotRecord? {
      switch self {
      case .profile(let bot): bot
      case .agent(let task), .schedule(let task): task.bot
      case .create: nil
      }
    }
  }

  let mode: Mode
  let finished: (BotRecord) -> Void
  @Environment(AppModel.self) private var app
  @Environment(\.dismiss) private var dismiss
  @State private var name: String
  @State private var instructions: String
  @State private var enabled: Bool
  @State private var saving = false
  @State private var failure: String?
  @State private var schedule: ScheduleDraft
  @State private var identifier = UUID().uuidString.lowercased()

  init(mode: Mode, finished: @escaping (BotRecord) -> Void) {
    self.mode = mode
    self.finished = finished
    let record = mode.record
    _name = State(initialValue: record?.name ?? (mode.id == "profile" ? "Harmony" : ""))
    _instructions = State(initialValue: record?.instructions ?? "")
    _enabled = State(initialValue: record?.enabled ?? true)
    if case .schedule(let task) = mode {
      _schedule = State(initialValue: ScheduleDraft(task.schedule))
    } else {
      _schedule = State(initialValue: ScheduleDraft(nil))
    }
  }

  private var settingUp: Bool { mode.id == "profile" && mode.record == nil }
  private var isProfile: Bool { mode.id == "profile" }

  private var title: String {
    switch mode {
    case .profile: "Customize Bot"
    case .create: "New Task"
    case .agent: "Edit Task"
    case .schedule: "Schedule"
    }
  }

  private var canSave: Bool {
    if case .schedule = mode { return true }
    guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
    if case .profile = mode { return true }
    return !instructions.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  var body: some View {
    NavigationStack {
      Form {
        if case .schedule = mode {
          SchedulePicker(schedule: $schedule)
        } else {
          Section("Name") { TextField("Name", text: $name) }
          // The Chat Bot is shaped by talking to it, not by written
          // instructions; only tasks carry an assignment.
          if !isProfile {
            Section("Instructions") {
              TextField("What should your Bot do?", text: $instructions, axis: .vertical)
                .lineLimit(4...12)
            }
          } else {
            Section {
              EmptyView()
            } footer: {
              Text("Tell your Bot in the chat how to behave and what to keep an eye on.")
            }
          }
          switch mode {
          case .agent, .profile, .schedule:
            if !settingUp { Toggle("Enabled", isOn: $enabled) }
          case .create:
            SchedulePicker(schedule: $schedule)
            Text("This task starts now. The schedule controls when it runs again.")
              .font(.footnote).foregroundStyle(.secondary)
          }
        }
      }
      .formStyle(.grouped)
      .disabled(saving)
      .navigationTitle(title)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }.disabled(saving)
        }
        ToolbarItem(placement: .confirmationAction) {
          Button(settingUp ? "Enable Bot" : mode.id == "new" ? "Start" : "Save") { saving = true }
            .disabled(!canSave || saving)
        }
      }
      .interactiveDismissDisabled(saving)
      .errorBanner(failure)
      .task(id: saving) {
        guard saving else { return }
        defer { saving = false }
        do {
          failure = nil
          let saved = try await save()
          dismiss()
          finished(saved)
        } catch is CancellationError {
          return
        } catch { failure = "Couldn’t save changes. \(explain(error))" }
      }
    }
  }

  private func update(_ record: BotRecord, title: String, now: Int64) async throws -> BotRecord {
    let edit = BotEdit(record.id, name: record.name == title ? nil : title,
      instructions: record.instructions == instructions ? nil : instructions,
      enabled: record.enabled == enabled ? nil : enabled, at: now)
    if edit.name == nil && edit.instructions == nil && edit.enabled == nil { return record }
    return try await app.connection.editBot(edit)
  }

  private func save() async throws -> BotRecord {
    let now = app.minter.now()
    let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
    switch mode {
    case .profile(let bot):
      if let bot { return try await update(bot, title: title, now: now) }
      return try await app.connection.saveBot(BotSave(bot: BotRecord.chatID, kind: .chat,
        name: title, instructions: instructions, enabled: true, at: now))
    case .create:
      return try await app.connection.startBot(BotSave(bot: identifier, kind: .agent,
        name: title, instructions: instructions, at: now), schedule: schedule.value)
    case .agent(let task):
      return try await update(task.bot, title: title, now: now)
    case .schedule(let task):
      try await app.connection.scheduleBot(task.id, on: schedule.value, at: now)
      return task.bot
    }
  }
}

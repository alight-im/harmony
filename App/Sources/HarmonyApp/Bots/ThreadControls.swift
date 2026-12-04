import AlightUIOutsiderUI
import Foundation
import HarmonyClient
import HarmonyCore
import Observation
import SwiftUI

/// The controls unique to a private conversation. ChatScreen owns its model,
/// so voice, the composer and the transcript always address the same thread.
@MainActor
@Observable
final class ThreadControls {
  let id: String
  var profile: BotRecord?
  var checkedProfile = false
  var reconnect = 0
  var task: BotTask?
  var editor: TaskEditor.Mode?
  var showsTasks = false
  var speaking = false
  var reply: ChatMessage?
  var sending = false
  var failure: String?

  init(id: String) { self.id = id }

  var isProfile: Bool { id == BotRecord.chatID }
  var name: String { profile?.name ?? task?.bot.name ?? (isProfile ? BotRecord.defaultName : "Task") }
  var enabled: Bool { isProfile ? profile?.enabled == true : task?.bot.enabled == true }

  func edit() {
    if isProfile { editor = .profile(profile) }
    else if let task { editor = .agent(task) }
  }

  func observe(_ connection: HarmonyConnection) async {
    do {
      if isProfile {
        failure = nil
        for try await snapshot in connection.bot(id) {
          if snapshot.value != nil || snapshot.isSynced {
            profile = snapshot.value
            checkedProfile = true
          }
        }
      } else {
        for try await snapshot in connection.botStatus(id) {
          task = snapshot.value
          if snapshot.isSynced { failure = task == nil ? "The task is no longer available." : nil }
        }
      }
    } catch is CancellationError {
      return
    } catch {
      failure = "Couldn’t load \(name). \(error)"
    }
  }
}

/// Adds Bot-specific destinations to the conversation's existing navigation stack.
struct ThreadPresentation: ViewModifier {
  let controls: ThreadControls?
  let model: ConversationModel
  @Environment(AppModel.self) private var app

  @ViewBuilder
  func body(content: Content) -> some View {
    if let controls {
      @Bindable var bot = controls
      Group {
        if controls.isProfile && controls.profile == nil {
          if controls.checkedProfile {
            SetupIntroduction { controls.edit() }
          } else if controls.failure != nil {
            Button("Try Again") { controls.reconnect += 1 }
          } else {
            ProgressView()
          }
        } else {
          content
        }
      }
        .task(id: controls.reconnect) { await controls.observe(app.connection) }
        .onChange(of: app.selectedTab) { _, selected in
          if selected != .bot { controls.speaking = false }
        }
        .onChange(of: controls.enabled) { _, enabled in
          if !enabled {
            controls.speaking = false
            controls.reply = nil
          }
        }
        .errorBanner(controls.failure)
        .sheet(item: $bot.editor) { mode in
          TaskEditor(mode: mode) { saved in
            if saved.kind == .chat { controls.profile = saved }
          }
          #if os(macOS)
            .frame(minWidth: 400, minHeight: 420)
          #endif
        }
        #if os(iOS)
          .fullScreenCover(isPresented: $bot.showsTasks) { TaskHistory(bot: $bot.profile) }
          .fullScreenCover(isPresented: $bot.speaking) { VoiceConversation(model: model, name: controls.name) }
        #else
          .sheet(isPresented: $bot.showsTasks) {
            TaskHistory(bot: $bot.profile).frame(minWidth: 450, minHeight: 540)
          }
        #endif
    } else {
      content
    }
  }
}

struct ThreadToolbar: ToolbarContent {
  let bot: ThreadControls

  var body: some ToolbarContent {
    if bot.reply != nil {
      ToolbarItem(placement: .principal) {
        Text("Reply").font(.headline)
      }
      ToolbarItem(placement: .primaryAction) {
        Button("Cancel reply", systemImage: "xmark") { bot.reply = nil }
          .disabled(bot.sending)
      }
    } else if bot.isProfile {
      ToolbarItem(placement: .principal) {
        Portrait(name: bot.name) { bot.showsTasks = true }
      }
      ToolbarItem(placement: .primaryAction) {
        #if os(iOS)
          Button { bot.speaking = true } label: { Label("Voice conversation with \(bot.name)", systemImage: "phone") }
            .disabled(!bot.enabled)
        #else
          Button { bot.showsTasks = true } label: { Label("Tasks", systemImage: "list.bullet") }
        #endif
      }
    } else {
      ToolbarItem(placement: .principal) {
        VStack(spacing: 1) {
          Text(bot.name).font(.headline).lineLimit(1)
          if let next = bot.task?.nextRun {
            let date = Date(timeIntervalSince1970: Double(next) / 1000)
            Text("Next run \(date.formatted(date: .abbreviated, time: .shortened))")
              .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
          }
        }
      }
      if let task = bot.task {
        ToolbarItem(placement: .primaryAction) {
          Menu {
            Button("Edit Task", systemImage: "pencil") { bot.edit() }
            Button("Schedule", systemImage: "clock") { bot.editor = .schedule(task) }
          } label: { Label("Task settings", systemImage: "ellipsis") }
        }
      }
    }
  }
}

private struct SetupIntroduction: View {
  let begin: () -> Void
  @Environment(\.openSidebar) private var openSidebar

  var body: some View {
    ViewThatFits(in: .vertical) {
      introduction
      ScrollView { introduction }
    }
    .toolbar {
      ToolbarItem(placement: .navigation) {
        Button(action: { openSidebar() }) { SidebarGlyph().reportsToolbarButtonRow() }
          .accessibilityLabel("Open sidebar")
      }
    }
  }

  private var introduction: some View {
    VStack(spacing: 18) {
      Face().frame(width: 82, height: 82)
      Text("Meet your Bot").font(.largeTitle.bold())
      Text("One ongoing conversation for this account. Give your Bot a name and instructions, then ask it to help or schedule a task.")
        .foregroundStyle(.secondary)
      Button("Set Up Bot", action: begin)
        .buttonStyle(.glassProminent)
        .controlSize(.large)
        .padding(.top, 12)
    }
    .multilineTextAlignment(.center)
    .frame(maxWidth: 350)
    .padding(28)
    .frame(maxWidth: .infinity)
  }
}

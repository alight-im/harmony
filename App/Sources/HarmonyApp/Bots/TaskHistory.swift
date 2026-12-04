import AlightUIOutsiderUI
import Foundation
import HarmonyClient
import HarmonyCore
import SwiftUI

/// The Chat Bot's profile and the work it delegated. Each filter has a server cursor.
struct TaskHistory: View {
  @Binding var bot: BotRecord?
  @Environment(AppModel.self) private var app
  @Environment(\.dismiss) private var dismiss
  @Environment(\.colorScheme) private var scheme
  @State private var filter = BotTaskFilter.all
  @State private var editor: TaskEditor.Mode?
  @State private var thread: String?
  @State private var editing: TaskEditor.Mode?
  @State private var failure: String?

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(spacing: 0) {
          profile
          TimelinePage(filter: filter, after: nil, open: open, edit: { editing = $0 })
            .id(filter)
        }
        .frame(maxWidth: 680)
        .padding(.horizontal, 22)
        .frame(maxWidth: .infinity)
      }
      .background((scheme == .dark ? Color(white: 0.045) : .white).ignoresSafeArea())
      #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
      #endif
      .navigationDestination(item: $thread) { id in
        ChatScreen(conversation: BotRecord.conversationID(for: id))
          #if os(iOS)
            .toolbar(.visible, for: .navigationBar)
          #endif
      }
      .errorBanner(failure)
      .task(id: editing?.id) {
        guard let request = editing, let id = request.record?.bot else { return }
        defer { editing = nil }
        do {
          for try await snapshot in app.connection.botStatus(id) where snapshot.isSynced {
            guard let task = snapshot.value else {
              failure = "The task is no longer available."
              return
            }
            if case .schedule = request { editor = .schedule(task) } else { editor = .agent(task) }
            return
          }
        } catch is CancellationError {
          return
        } catch { failure = "Couldn’t load the task. \(explain(error))" }
      }
      .sheet(item: $editor) { mode in
        TaskEditor(mode: mode) { saved in
          if saved.kind == .chat, (bot?.updated ?? 0) <= saved.updated { bot = saved }
          if case .create = mode { open(saved) }
        }
        #if os(macOS)
          .frame(minWidth: 400, minHeight: 420)
        #endif
      }
    }
  }

  private func open(_ bot: BotRecord) { thread = bot.id }

  private var profile: some View {
    VStack(spacing: 9) {
      ZStack(alignment: .top) {
        HStack {
          Button { dismiss() } label: {
            Image(systemName: "xmark")
              .frame(width: AlightMetrics.floatingButtonSize, height: AlightMetrics.floatingButtonSize)
              .glassCircle()
          }.accessibilityLabel("Close tasks")
          Spacer()
          HStack(spacing: 0) {
            Menu {
              Picker("Show", selection: $filter) {
                Text("All Tasks").tag(BotTaskFilter.all)
                Text("Running").tag(BotTaskFilter.running)
                Text("Scheduled").tag(BotTaskFilter.scheduled)
              }
            } label: {
              Image(systemName: filter == .all ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill")
                .frame(width: AlightMetrics.floatingButtonSize, height: AlightMetrics.floatingButtonSize)
            }.accessibilityLabel("Filter tasks")
            Menu {
              Button("New Task", systemImage: "plus") { editor = .create }
              Button("Edit Bot", systemImage: "pencil") { editor = .profile(bot) }
            } label: {
              Image(systemName: "ellipsis").frame(width: AlightMetrics.floatingButtonSize, height: AlightMetrics.floatingButtonSize)
            }.accessibilityLabel("More options")
          }
          .menuIndicator(.hidden)
          .alightSurface(.glass(interactive: true), in: Capsule())
        }
        .font(.title3.weight(.medium))
        .foregroundStyle(.primary)
        .tint(Color.primary)
        Button { editor = .profile(bot) } label: {
          Face().frame(width: 56, height: 56)
            .overlay(alignment: .bottomTrailing) {
              Image(systemName: "pencil").font(.body.weight(.medium))
                .frame(width: 30, height: 30).alightSurface(.glass, in: Circle())
                .offset(x: 8, y: 8)
            }
        }
        .accessibilityLabel("Edit Bot")
      }
      Text(bot?.name ?? "Harmony").font(.title3.bold()).multilineTextAlignment(.center)
    }
    .buttonStyle(.plain)
    .padding(.top, 5).padding(.bottom, 16)
  }
}

/// One live window. Moving its lower boundary replaces the next subscription.
private struct TimelinePage: View {
  let filter: BotTaskFilter
  let after: String?
  let open: (BotRecord) -> Void
  let edit: (TaskEditor.Mode) -> Void
  @Environment(AppModel.self) private var app
  @State private var page: BotTaskPage?
  @State private var failure: String?
  @State private var attempt = 0
  @State private var more = false

  var body: some View {
    LazyVStack(spacing: 0) {
      if let page {
        if page.items.isEmpty && after == nil {
          VStack(spacing: 18) {
            Text(filter == .all ? "Ask your Bot to take on a task or start one here." :
                  filter == .running ? "No tasks are running." : "No tasks are scheduled.")
              .multilineTextAlignment(.center).foregroundStyle(.secondary)
            Button("New Task", systemImage: "plus") { edit(.create) }
              .font(.headline).controlSize(.large).buttonStyle(.bordered).tint(Color.primary)
          }
          .padding(.vertical, 48)
        }
        ForEach(page.items) { task in
          Button { open(task.bot) } label: { TaskRow(task: task) }
            .buttonStyle(.plain)
            .contextMenu {
              Button("Edit Task", systemImage: "pencil") { edit(.agent(task)) }
              Button("Schedule", systemImage: "clock") { edit(.schedule(task)) }
            }
          Divider()
        }
        if let next = page.next {
          if more {
            TimelinePage(filter: filter, after: next, open: open, edit: edit).id(next)
          } else {
            Button("Earlier Tasks") { more = true }.padding()
          }
        }
      } else if failure != nil {
        Button("Try Again") { attempt += 1 }.padding()
      } else {
        ProgressView().padding()
      }
    }
    .errorBanner(failure)
    .task(id: attempt) {
      do {
        failure = nil
        for try await snapshot in app.connection.botTasks(after: after, filter: filter) {
          if snapshot.isSynced || !snapshot.value.items.isEmpty { page = snapshot.value }
        }
      } catch is CancellationError {
        return
      } catch { failure = "Couldn’t load tasks. \(explain(error))" }
    }
  }
}

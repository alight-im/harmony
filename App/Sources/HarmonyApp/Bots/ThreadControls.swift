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
  /// Where the Bot's portrait zooms from into its tasks, as a hero.
  var heroSpace: Namespace.ID?

  /// The portrait's id in ``heroSpace``.
  static let heroID = "bot-portrait"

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
  @Namespace private var heroSpace

  @ViewBuilder
  func body(content: Content) -> some View {
    if let controls {
      @Bindable var bot = controls
      Group {
        if controls.isProfile && controls.profile == nil {
          if controls.checkedProfile {
            SetupIntroduction(controls: controls)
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
        .onAppear { controls.heroSpace = heroSpace }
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
          // Full screen, pulled down to close, with the Bot's portrait
          // zooming into it as the hero.
          .fullScreenCover(isPresented: $bot.showsTasks) {
            TaskHistory(bot: $bot.profile)
              .navigationTransition(.zoom(sourceID: ThreadControls.heroID, in: heroSpace))
          }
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
        if let space = bot.heroSpace {
          Portrait(name: bot.name) { bot.showsTasks = true }
            .matchedTransitionSource(id: ThreadControls.heroID, in: space)
        } else {
          Portrait(name: bot.name) { bot.showsTasks = true }
        }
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

/// The Chat Bot's first screen: the Bot, a word from it and Continue. The
/// Bot is created at once, with no form, and the thread opens on its
/// greeting; it is shaped by talking to it from there.
private struct SetupIntroduction: View {
  let controls: ThreadControls
  @Environment(AppModel.self) private var app
  @Environment(\.openSidebar) private var openSidebar
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var starting = false
  @State private var failure: String?
  @State private var floating = false

  /// Whether the plan includes the Bot (`com.harmony.ai.bot`).
  private var included: Bool { app.account?.allows(.bot) ?? false }

  var body: some View {
    ZStack {
      background
      VStack(spacing: 0) {
        Spacer(minLength: 24)
        VStack(spacing: 14) {
          SpeechBubble(text: "What can I look into for you?")
          Face()
            .frame(width: 180, height: 180)
            .shadow(color: .black.opacity(0.12), radius: 24, y: 14)
            .offset(y: floating ? -6 : 6)
        }
        Spacer(minLength: 24)
        VStack(spacing: 10) {
          Text("Meet your Bot").font(.title.bold())
          Text(included
            ? "Your Bot works in the background all day, looks things up on its own and texts you when something needs you."
            : "The Bot comes with paid plans. It works in the background all day and texts you when something needs you.")
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 32)
        .frame(maxWidth: 420)
        Button { starting = true } label: {
          Text(starting ? "Starting…" : "Continue")
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: 54)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .foregroundStyle(colorScheme == .dark ? Color.black : Color.white)
        .background(Capsule().fill(colorScheme == .dark ? Color.white : Color(white: 0.1)))
        .opacity(included ? 1 : 0.4)
        .disabled(!included || starting)
        .frame(maxWidth: 420)
        .padding(.horizontal, 24)
        .padding(.top, 28)
        .padding(.bottom, 12)
      }
    }
    .toolbar {
      ToolbarItem(placement: .sidebarButton) {
        Button(action: { openSidebar() }) { SidebarGlyph().reportsToolbarButtonRow() }
          .accessibilityLabel("Open sidebar")
      }
    }
    .errorBanner(failure)
    .onAppear {
      guard !reduceMotion else { return }
      withAnimation(.easeInOut(duration: 2.4).repeatForever(autoreverses: true)) { floating = true }
    }
    .task(id: starting) {
      guard starting else { return }
      defer { starting = false }
      do {
        failure = nil
        let saved = try await app.connection.saveBot(BotSave(
          bot: BotRecord.chatID, kind: .chat, name: BotRecord.defaultName, instructions: "", enabled: true,
          at: app.minter.now()))
        controls.profile = saved
      } catch is CancellationError {
        return
      } catch {
        failure = "Couldn’t start your Bot. \(error.localizedDescription)"
      }
    }
  }

  /// Sky blue at the top, fading to the page at the bottom, with a soft
  /// glow behind the Bot.
  private var background: some View {
    ZStack {
      LinearGradient(
        stops: [
          .init(color: Color(red: 0.0, green: 0.6, blue: 0.98), location: 0),
          .init(color: Color(red: 0.2, green: 0.76, blue: 1), location: 0.45),
          .init(color: colorScheme == .dark ? .black : Color(white: 0.97), location: 0.82),
        ],
        startPoint: .top, endPoint: .bottom)
      RadialGradient(
        colors: [.white.opacity(colorScheme == .dark ? 0.12 : 0.35), .clear],
        center: UnitPoint(x: 0.5, y: 0.42), startRadius: 0, endRadius: 280)
    }
    .ignoresSafeArea()
  }
}

/// The Bot's thought, in a glassy bubble with a small trailing dot.
private struct SpeechBubble: View {
  let text: String

  var body: some View {
    VStack(spacing: 6) {
      Text(text)
        .font(.title3.weight(.medium))
        .foregroundStyle(.white)
        .multilineTextAlignment(.center)
        .padding(.horizontal, 22)
        .padding(.vertical, 14)
        .background(
          RoundedRectangle(cornerRadius: 22, style: .continuous)
            .fill(Color(red: 0.35, green: 0.85, blue: 1).opacity(0.9))
            .shadow(color: .black.opacity(0.08), radius: 10, y: 4))
      Circle()
        .fill(Color(red: 0.35, green: 0.85, blue: 1).opacity(0.9))
        .frame(width: 12, height: 12)
    }
    .frame(maxWidth: 280)
  }
}

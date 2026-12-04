import AlightUIOutsiderUI
import Foundation
import HarmonyClient
import HarmonyCore
import SwiftUI

/// The signed-in account's permanent Chat Bot thread. Tasks open over the
/// thread so returning preserves the user's position, draft and uploads.
struct BotScreen: View {
  @Environment(AppModel.self) private var app
  @Environment(\.openSidebar) private var openSidebar
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.colorScheme) private var scheme
  @State private var conversation: ConversationModel
  @State private var bot: BotRecord?
  @State private var failure: String?
  @State private var showingTasks = false
  @State private var speaking = false
  @State private var reply: ChatMessage?
  @FocusState private var focused: Bool
  @State private var headerHeight: CGFloat = 88

  init(app: AppModel) {
    _conversation = State(initialValue: ConversationModel(
      id: BotRecord.chatConversationID, connection: app.connection, files: app.files, minter: app.minter))
  }

  private var name: String { bot?.name ?? "Harmony" }

  var body: some View {
    GeometryReader { proxy in
      let margin = min(22, proxy.size.width * 0.057)
      let width = min(max(1, proxy.size.width - 2 * margin), 720)
      VStack(spacing: 0) {
        ZStack(alignment: .top) {
          Transcript(model: conversation, width: width, topInset: headerHeight + 12, reply: beginReply)
            .blur(radius: reply == nil ? 0 : 17)
            .allowsHitTesting(reply == nil)
            .accessibilityHidden(reply != nil)
          if let reply {
            focusedReply(reply, width: width)
          }
          header
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { headerHeight = $0 }
        }
        ZStack {
          MessageField(model: conversation, name: name, reply: nil,
                       active: reply == nil && !speaking && !showingTasks && app.selectedTab == .bot, focused: $focused)
            .opacity(reply == nil ? 1 : 0)
            .allowsHitTesting(reply == nil)
            .accessibilityHidden(reply != nil)
            .frame(height: reply == nil ? nil : 0).clipped()
          if let reply {
            MessageField(model: conversation, name: name, reply: reply,
                         active: !showingTasks && app.selectedTab == .bot, sent: endReply, focused: $replyFocused)
              .id(reply.id)
          }
        }
        .padding(.bottom, 8)
        #if os(iOS)
          if !focused && reply == nil && proxy.size.height > 330 {
            destinations
          }
        #endif
      }
      .frame(width: width)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    .background((scheme == .dark ? Color.black : Color.white).ignoresSafeArea())
    .task { await conversation.run() }
    .task {
      do {
        for try await snapshot in app.connection.bot(BotRecord.chatID) { bot = snapshot.value }
      } catch is CancellationError {
        return
      } catch { failure = "Couldn’t load your Bot. \(error)" }
    }
    .errorBanner(failure ?? conversation.failure.map { String(describing: $0) } ?? conversation.replyFailure)
    .onChange(of: app.selectedTab) { _, selected in
      if selected != .bot { focused = false; replyFocused = false; speaking = false }
    }
    #if os(iOS)
      .toolbar(.hidden, for: .tabBar)
      .fullScreenCover(isPresented: $showingTasks) { TaskHistory(bot: $bot) }
      .fullScreenCover(isPresented: $speaking) { VoiceConversation(model: conversation, name: name) }
    #else
      .sheet(isPresented: $showingTasks) { TaskHistory(bot: $bot).frame(minWidth: 450, minHeight: 540) }
    #endif
  }

  @FocusState private var replyFocused: Bool

  private var header: some View {
    ZStack(alignment: .top) {
      HStack {
        if reply == nil && Platform.isTouchDevice {
          Button { openSidebar() } label: {
            SidebarGlyph().frame(width: 40, height: 40)
              .alightSurface(.glass(interactive: true), in: Circle()).frame(width: 44, height: 44)
          }.accessibilityLabel("Open sidebar")
        }
        Spacer()
        if reply != nil {
          Button(action: endReply) { symbol("xmark") }.accessibilityLabel("Close reply")
        } else {
          #if os(iOS)
            Button { focused = false; speaking = true } label: { symbol("phone") }
              .accessibilityLabel("Voice conversation with \(name)")
          #else
            Button { showingTasks = true } label: { symbol("list.bullet") }.accessibilityLabel("Tasks")
          #endif
        }
      }
      Portrait(name: name) {
        focused = false
        replyFocused = false
        showingTasks = true
      }
      .padding(.horizontal, 51)
    }
    .padding(.top, 4)
    .buttonStyle(.plain)
  }

  private func symbol(_ symbol: String) -> some View {
    Image(systemName: symbol).font(.body.weight(.medium))
      .frame(width: 40, height: 40)
      .alightSurface(.glass(interactive: true), in: Circle())
      .frame(width: 44, height: 44)
  }

  private static let replyDate: DateFormatter = {
    let format = DateFormatter()
    format.locale = .autoupdatingCurrent
    format.timeZone = .autoupdatingCurrent
    format.doesRelativeDateFormatting = true
    format.dateStyle = .medium
    format.timeStyle = .short
    return format
  }()

  private func focusedReply(_ message: ChatMessage, width: CGFloat) -> some View {
    let date = Date(timeIntervalSince1970: Double(message.record.created) / 1000)
    return ScrollView {
      VStack(spacing: 14) {
        Text(Self.replyDate.string(from: date))
          .font(.caption).foregroundStyle(.secondary)
        Bubble(message: message, width: width, reply: beginReply, jump: { _ in endReply() }, focused: true)
      }
      .padding(.vertical, 14)
    }
    .defaultScrollAnchor(.bottom)
    .padding(.top, headerHeight)
    .background(Color.black.opacity(scheme == .dark ? 0.52 : 0.06).ignoresSafeArea())
    .task(id: message.id) { replyFocused = true }
  }

  private func beginReply(_ message: ChatMessage) {
    focused = false
    withAnimation(reduceMotion ? nil : .snappy(duration: 0.23)) { reply = message }
  }

  private func endReply() {
    replyFocused = false
    withAnimation(reduceMotion ? nil : .snappy(duration: 0.23)) { reply = nil }
  }

  /// During composition the keyboard takes the tab strip's place.
  private var destinations: some View {
    HStack(spacing: 4) {
      destination(.home)
      destination(.bot)
      Button { showingTasks = true } label: {
        Image(systemName: "checkmark.seal").frame(maxWidth: .infinity, minHeight: 44)
      }.accessibilityLabel("Tasks").foregroundStyle(.secondary)
      destination(.more)
    }
    .frame(maxWidth: 400).font(.title3).buttonStyle(.plain)
  }

  private func destination(_ tab: HarmonyTab) -> some View {
    Button { app.select(tab) } label: {
      Group {
        if tab == .bot {
          Face(template: true).frame(width: 20, height: 20)
            .frame(width: 60, height: 38).background(.primary.opacity(0.12), in: Capsule())
        } else {
          Image(systemName: tab.systemImage).foregroundStyle(.secondary)
        }
      }
      .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
    }
    .accessibilityLabel(tab.title)
    .accessibilityAddTraits(tab == .bot ? .isSelected : [])
  }
}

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
  @State private var sending = false
  @State private var headerHeight: CGFloat = 88

  init(app: AppModel) {
    _conversation = State(initialValue: ConversationModel(
      id: BotRecord.chatConversationID, connection: app.connection, files: app.files, minter: app.minter))
  }

  private var name: String { bot?.name ?? "Harmony" }

  var body: some View {
    BotThreadLayout(
      model: conversation, name: name, reply: reply, sending: $sending,
      onAccepted: { if reply != nil { endReply() } }
    ) { width in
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
    }
    .alightSurface(.page)
    .task { await conversation.run() }
    .task {
      do {
        for try await snapshot in app.connection.bot(BotRecord.chatID) { bot = snapshot.value }
      } catch is CancellationError {
        return
      } catch { failure = "Couldn’t load your Bot. \(error)" }
    }
    .errorBanner(failure)
    .onChange(of: app.selectedTab) { _, selected in
      if selected != .bot { speaking = false }
    }
    #if os(iOS)
      .fullScreenCover(isPresented: $showingTasks) { TaskHistory(bot: $bot) }
      .fullScreenCover(isPresented: $speaking) { VoiceConversation(model: conversation, name: name) }
    #else
      .sheet(isPresented: $showingTasks) { TaskHistory(bot: $bot).frame(minWidth: 450, minHeight: 540) }
    #endif
  }

  private var header: some View {
    ZStack(alignment: .top) {
      HStack {
        if reply == nil && Platform.isTouchDevice {
          Button { openSidebar() } label: {
            SidebarGlyph()
              .frame(width: AlightMetrics.floatingButtonSize, height: AlightMetrics.floatingButtonSize)
              .glassCircle()
          }.accessibilityLabel("Open sidebar")
        }
        Spacer()
        if reply != nil {
          Button(action: endReply) { symbol("xmark") }.disabled(sending).accessibilityLabel("Close reply")
        } else {
          #if os(iOS)
            Button { speaking = true } label: { symbol("phone") }
              .accessibilityLabel("Voice conversation with \(name)")
          #else
            Button { showingTasks = true } label: { symbol("list.bullet") }.accessibilityLabel("Tasks")
          #endif
        }
      }
      Portrait(name: name) {
        showingTasks = true
      }
      .padding(.horizontal, 51)
    }
    .padding(.top, 4)
    .buttonStyle(.plain)
  }

  private func symbol(_ symbol: String) -> some View {
    Image(systemName: symbol)
      .font(.title3.weight(.medium))
      .foregroundStyle(.primary)
      .frame(width: AlightMetrics.floatingButtonSize, height: AlightMetrics.floatingButtonSize)
      .glassCircle()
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
  }

  private func beginReply(_ message: ChatMessage) {
    guard !sending else { return }
    withAnimation(reduceMotion ? nil : .snappy(duration: 0.23)) { reply = message }
  }

  private func endReply() {
    withAnimation(reduceMotion ? nil : .snappy(duration: 0.23)) { reply = nil }
  }
}

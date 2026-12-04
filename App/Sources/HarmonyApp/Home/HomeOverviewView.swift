import AlightUI
import HarmonyClient
import HarmonyCore
import SwiftUI

/// The touch Home tab: a calm landing surface for returning to the account's
/// conversations. AlightBot remains the place where a brand-new conversation
/// starts; Home is where the person picks up threads they already have.
struct HomeOverviewView: View {
  @Environment(AppModel.self) private var app
  @Environment(\.openSidebar) private var openSidebar

  private var conversations: [ConversationRecord] {
    app.list.sections.recent.filter { $0.kind != .work }
  }

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 24) {
          greeting
          askButton
          recentSection
        }
        .padding(.horizontal, 22)
        .padding(.top, 10)
        .padding(.bottom, 96)
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      .scrollIndicators(.hidden)
      .alightSurface(.page)
      .toolbar {
        ToolbarItem(placement: .navigation) {
          Button { openSidebar() } label: { SidebarGlyph().reportsToolbarButtonRow() }
            .accessibilityLabel("Open sidebar")
        }
        ToolbarItem(placement: .primaryAction) {
          Button { app.startNewConversation() } label: {
            Image(systemName: "square.and.pencil")
          }
          .accessibilityLabel("New chat")
        }
      }
      #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
      #endif
      .navigationTitle("")
    }
  }

  private var greeting: some View {
    VStack(alignment: .leading, spacing: 7) {
      Text(Self.greetingText)
        .font(.system(.largeTitle, design: .serif, weight: .bold))
      Text("Pick up where you left off.")
        .font(.title3)
        .foregroundStyle(.secondary)
    }
    .padding(.top, 18)
  }

  /// A composer-shaped affordance rather than a second composer: tapping it
  /// moves to AlightBot's real composer, with drafts and attachments intact.
  private var askButton: some View {
    Button { app.startNewConversation() } label: {
      HStack(spacing: 12) {
        Image(systemName: "plus")
          .font(.title3.weight(.medium))
        Text("Ask anything")
          .font(.body)
          .foregroundStyle(.secondary)
          .frame(maxWidth: .infinity, alignment: .leading)
        Image(systemName: "mic")
          .font(.title3)
      }
      .foregroundStyle(.primary)
      .padding(.horizontal, 18)
      .frame(height: 48)
      .glassEffect(.regular.interactive(), in: Capsule())
      .contentShape(Capsule())
    }
    .buttonStyle(.plain)
    .accessibilityLabel("Ask AlightBot")
  }

  private var recentSection: some View {
    VStack(alignment: .leading, spacing: 4) {
      if !conversations.isEmpty {
        Text("Recent chats")
          .font(.subheadline)
          .foregroundStyle(.secondary)
          .padding(.horizontal, 10)
          .padding(.bottom, 5)
        ForEach(conversations.prefix(8)) { conversation in
          HomeConversationRow(conversation: conversation) {
            app.open(conversation)
          }
          .transition(.move(edge: .top).combined(with: .opacity))
        }
      } else if !app.list.isSynced {
        ProgressView()
          .frame(maxWidth: .infinity)
          .padding(.top, 36)
      } else {
        VStack(alignment: .leading, spacing: 8) {
          Text("No chats yet")
            .font(.headline)
          Text("Start with AlightBot and your conversations will be here.")
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10)
        .padding(.top, 16)
      }
    }
    .animation(.snappy(duration: 0.24), value: conversations.map(\.conversation))
  }

  private static var greetingText: String {
    let hour = Calendar.current.component(.hour, from: Date())
    switch hour {
    case 5..<12: return "Good morning"
    case 12..<17: return "Good afternoon"
    case 17..<22: return "Good evening"
    default: return "Good night"
    }
  }
}

/// One recent conversation on Home. Unlike the dense sidebar row this is a
/// large, thumb-sized row with the unread and running state beside its title.
private struct HomeConversationRow: View {
  let conversation: ConversationRecord
  let open: () -> Void

  var body: some View {
    Button(action: open) {
      HStack(spacing: 12) {
        Image(systemName: "bubble.left")
          .font(.subheadline)
          .foregroundStyle(.secondary)
          .frame(width: 24)
        Text(conversation.title)
          .font(.body)
          .foregroundStyle(.primary)
          .lineLimit(1)
        Spacer(minLength: 10)
        if conversation.runState != .idle {
          ProgressView()
            .controlSize(.mini)
        } else if conversation.unread {
          Circle()
            .fill(Color.accentColor)
            .frame(width: 8, height: 8)
        }
      }
      .padding(.horizontal, 12)
      .frame(minHeight: 52)
      .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
    .buttonStyle(.plain)
    .alightSurface(.clear, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    .accessibilityLabel(conversation.title)
  }
}

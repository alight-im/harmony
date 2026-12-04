import AlightUIOutsiderUI
import Foundation
import HarmonyClient
import HarmonyCore
import SwiftUI

/// Follows new text while at the bottom, leaving earlier messages in place during reading.
struct Transcript: View {
  let model: ConversationModel
  let width: CGFloat
  let topInset: CGFloat
  let reply: (ChatMessage) -> Void
  @State private var following = true
  @State private var retry = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    ScrollViewReader { reader in
      ScrollView {
        LazyVStack(spacing: 14) {
          let messages = model.shownMessages
          ForEach(messages, id: \.rowIdentity) { message in
            if message.role == .system {
              ForEach(message.parts) { part in
                if let event = part.event, !event.text.isEmpty {
                  Text(event.text).font(.footnote).foregroundStyle(.secondary)
                }
              }
            } else {
              VStack(alignment: .trailing, spacing: 3) {
                Bubble(message: message, width: width, reply: reply) { id in
                  guard let target = messages.first(where: { $0.id == id }) else { return }
                  withAnimation(reduceMotion ? nil : .snappy) { reader.scrollTo(target.rowIdentity, anchor: .center) }
                }
                if message.role == .user, message.id == latestUser {
                  if let receipt {
                    Text(receipt).font(.caption).foregroundStyle(.secondary).padding(.trailing, 14)
                  }
                }
              }
            }
          }
          if model.replyFailure != nil {
            VStack(alignment: .trailing, spacing: 6) {
              if let failed = model.unsent {
                Text(verbatim: failed.text).lineLimit(3).multilineTextAlignment(.leading)
                ForEach(failed.attachments) { item in AttachmentChip(attachment: item) }
              }
              Button("Retry Reply", systemImage: "arrow.clockwise") { retry = true }
                .disabled(retry || model.isReplying)
            }.frame(maxWidth: .infinity, alignment: .trailing)
          }
          Color.clear.frame(height: 1).id("end")
        }
        .padding(.top, topInset)
      }
      .defaultScrollAnchor(.bottom)
      .scrollDismissesKeyboard(.interactively)
      .onScrollGeometryChange(for: Bool.self) { scroll in
        scroll.visibleRect.maxY >= scroll.contentSize.height - 70
      } action: { _, nearBottom in following = nearBottom }
      .onChange(of: model.messages.last?.id) { _, _ in
        if following || model.messages.last?.role == .user { reader.scrollTo("end", anchor: .bottom) }
      }
      .onChange(of: model.messages.last?.text.utf8.count) { _, _ in
        if following { reader.scrollTo("end", anchor: .bottom) }
      }
      .overlay(alignment: .bottom) {
        if !following {
          Button {
            withAnimation(reduceMotion ? nil : .snappy) { reader.scrollTo("end", anchor: .bottom) }
          } label: {
            Image(systemName: "arrow.down").frame(width: 44, height: 44)
              .alightSurface(.glass(interactive: true), in: Circle())
          }.buttonStyle(.plain).accessibilityLabel("Latest messages").padding(.bottom, 8)
        }
      }
    }
    .task(id: retry) {
      guard retry else { return }
      defer { retry = false }
      _ = await model.retryFailedReply()
    }
  }

  /// A reply is evidence the worker opened a turn. A local optimistic insert is not.
  private var latestUser: String? {
    guard let last = model.messages.last else { return nil }
    return last.role == .user ? last.id : last.record.parent
  }

  private var receipt: String? {
    guard model.isSynced, let last = model.messages.last else { return nil }
    if last.role == .user { return nil }
    if last.role == .assistant && (last.isStreaming || last.record.state == .sent) { return "Seen" }
    return nil
  }
}

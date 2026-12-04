import AlightUIOutsiderUI
import Foundation
import HarmonyClient
import HarmonyCore
import SwiftUI

/// A horizontal pull selects a reply. Vertical movement stays with the transcript.
struct Bubble: View {
  let message: ChatMessage
  let width: CGFloat
  let reply: (ChatMessage) -> Void
  let jump: (String) -> Void
  var focused = false
  @GestureState private var translation: CGFloat = 0
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.colorScheme) private var scheme
  @Environment(\.dynamicTypeSize) private var typeSize

  private var sent: Bool { message.role == .user }
  private var quotable: Bool { message.record.state == .sent && message.role != .system && !focused }
  private var alignment: HorizontalAlignment { sent ? .trailing : .leading }

  var body: some View {
    HStack(spacing: 0) {
      if sent { Spacer(minLength: 0) }
      VStack(alignment: alignment, spacing: 5) {
        if let quote = message.record.quote {
          Button { jump(quote.message) } label: {
            HStack(spacing: 6) {
              Image(systemName: "arrowshape.turn.up.left")
              Text(quote.excerpt).lineLimit(2).multilineTextAlignment(.leading)
            }
            .font(.footnote).foregroundStyle(.secondary)
            .padding(9).background(.quaternary, in: RoundedRectangle(cornerRadius: 16))
          }.buttonStyle(.plain)
        }
        ForEach(message.attachments) { item in
          if item.kind == .image || item.mimeType.hasPrefix("image/") {
            Picture(attachment: item)
              .frame(maxWidth: min(width * 0.53, 300), maxHeight: focused ? 142 : 440)
          } else {
            AttachmentChip(attachment: item)
          }
        }
        if !message.text.isEmpty {
          Text(verbatim: message.text)
            .font(.body).lineLimit(focused ? 5 : nil)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 15).padding(.vertical, 9)
            .foregroundStyle(sent ? Color.white : Color.primary)
            .background(bubbleColor, in: RoundedRectangle(cornerRadius: 21, style: .continuous))
        } else if message.isStreaming {
          ProgressView().controlSize(.small).padding(.horizontal, 20).padding(.vertical, 12)
            .background(bubbleColor, in: Capsule())
            .accessibilityLabel("Typing")
        }
      }
      .frame(maxWidth: min(width * (typeSize.isAccessibilitySize ? 1 : 0.85), 540),
             alignment: sent ? .trailing : .leading)
      .contentShape(Rectangle())
      .contextMenu {
        if quotable {
          Button("Reply", systemImage: "arrowshape.turn.up.left") { reply(message) }
        }
        if !message.text.isEmpty {
          Button("Copy", systemImage: "doc.on.doc") { MessageClipboard.copy(message.text) }
          Button("Read Aloud", systemImage: "speaker.wave.2") {
            ReplySpeaker.shared.toggle(message.id, text: message.text)
          }
        }
      }
      .offset(x: reduceMotion ? 0 : translation)
      .overlay(alignment: .leading) {
        if translation > 0 {
          Image(systemName: "arrow.turn.down.right").font(.body.bold())
            .opacity(min(1, translation / 38)).padding(.leading, 9)
            .accessibilityHidden(true)
        }
      }
      .simultaneousGesture(swipe, including: quotable ? .all : .subviews)
      .sensoryFeedback(.selection, trigger: translation >= 42) { _, crossed in crossed }
      .animation(reduceMotion ? nil : .snappy(duration: 0.19), value: translation == 0)
      if !sent { Spacer(minLength: 0) }
    }
  }

  private var bubbleColor: Color {
    if sent { return Color(red: 0, green: 0.64, blue: 1) }
    if focused { return Color.primary.opacity(0.13) }
    return Color(white: scheme == .dark ? 0.133 : 0.92)
  }

  private var swipe: some Gesture {
    DragGesture(minimumDistance: 14)
      .updating($translation) { drag, value, _ in
        let delta = drag.translation
        if quotable && delta.width > abs(delta.height) * 1.5 { value = min(delta.width, 55) }
      }
      .onEnded { drag in
        let delta = drag.translation
        if quotable && delta.width >= 42 && delta.width > abs(delta.height) * 1.5 { reply(message) }
      }
  }
}

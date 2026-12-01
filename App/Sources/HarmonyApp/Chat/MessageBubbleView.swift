import HarmonyClient
import HarmonyCore
import SwiftUI

/// One message of the conversation: the person's own bubble, or the
/// assistant's reply with its activity row, text, tool runs, artifact cards,
/// failure notes and controls.
struct MessageBubbleView: View {
  var message: ChatMessage
  var messageDensity: MessageDensity = .comfortable
  /// Whether the footer controls show; a reply still being written has none.
  var showsControls = true
  /// Whether another reply is in progress, which turns retry off.
  var isBusy = false
  var onEdit: () -> Void
  var onRetry: () -> Void
  var onSelectVersion: (String) -> Void
  var onOpenArtifact: (ArtifactView) -> Void = { _ in }

  @Environment(ToastCenter.self) private var toastCenter
  @Environment(AppModel.self) private var app
  private var speaker: ReplySpeaker { .shared }
  @Environment(SendFlight.self) private var flight: SendFlight?

  /// The activity row whose details are open: `leadRow` for the one at the
  /// top, else the id of the tool run it shows.
  @State private var presentedRow: Int?
  private static let leadRow = -1
  /// Thinking stays up a moment even when the reply starts at once.
  @State private var showsThinkingAtLeast = false

  var body: some View {
    Group {
      if message.role == .assistant {
        assistantBubble
      } else {
        userBubble
      }
    }
    .task(id: message.id) {
      guard message.role == .assistant, message.isStreaming else { return }
      showsThinkingAtLeast = true
      while flight?.holdsThinking == true {
        // A cancelled task would not wait here, so it stops instead of spinning.
        guard await Task.sleepUnlessCancelled(for: .milliseconds(50)) else { return }
      }
      await Task.sleepUnlessCancelled(for: .milliseconds(900))
      showsThinkingAtLeast = false
    }
    .sheet(
      isPresented: Binding(
        get: { presentedRow != nil },
        set: { if !$0 { presentedRow = nil } }
      )
    ) {
      if let row = presentedRow {
        MessageActivitySheet(activity: row == Self.leadRow ? activity : inlineActivity(row))
      }
    }
  }

  // MARK: The person's message

  private var userBubble: some View {
    VStack(alignment: .trailing, spacing: messageDensity.bubbleInternalSpacing) {
      if !message.attachments.isEmpty {
        AttachmentCarouselView(attachments: message.attachments)
          .frame(maxWidth: .infinity, alignment: .trailing)
      }
      HStack {
        Spacer(minLength: 28)
        // The person's own words, as typed or pasted. Markdown here turned a
        // pasted log into hundreds of nested texts and overflowed the stack.
        Text(verbatim: message.text.isEmpty ? " " : message.text)
          .font(.system(size: ChatTypography.bodySize))
          .lineSpacing(ChatTypography.lineSpacing)
          .fixedSize(horizontal: false, vertical: true)
          .opacity(flight?.hides(message.id) == true ? 0 : 1)
          .padding(messageDensity.bubblePadding)
          .background {
            let hidden = flight?.hides(message.id) == true
            RoundedRectangle(cornerRadius: 18, style: .continuous)
              .fill(Color.harmonyBubble)
              .opacity(hidden ? 0 : 1)
              .animation(hidden ? nil : .easeOut(duration: 0.2), value: hidden)
          }
          .onGeometryChange(for: CGRect.self) {
            #if os(iOS)
              $0.frame(in: .named(SendFlight.contentSpaceName))
            #else
              $0.frame(in: .global)
            #endif
          } action: { frame in
            flight?.report(message.id, frame)
          }
          .contextMenu {
            Button(action: copy) { Label("Copy", systemImage: "doc.on.doc") }
            Button(action: onEdit) { Label("Edit", systemImage: "pencil") }
            // Branching a conversation into a new one has no HarmonyClient call yet.
            Button {
            } label: {
              Label("Branch", systemImage: "arrow.triangle.branch")
            }
            .disabled(true)
            if message.position.hasAlternatives {
              Menu {
                versionPicker
              } label: {
                Label("Versions", systemImage: "clock.arrow.circlepath")
              }
            }
          }
      }
    }
  }

  // MARK: The assistant's reply

  private var assistantBubble: some View {
    VStack(alignment: .leading, spacing: messageDensity.bubbleInternalSpacing) {
      // One slot for the activity row, so it never changes place or identity
      // as the reply goes from waiting to thinking to text.
      if showsActivityRow {
        activityRow
      }

      // A bare Thinking row gives its place to the reply text, so the bubble
      // never grows by both and shrinks back.
      if !showsActivityRow || shownActivity.hasDetails {
        if hasTools {
          let lead = leadRunIDs
          VStack(alignment: .leading, spacing: messageDensity.bubbleInternalSpacing) {
            ForEach(Array(segments.enumerated()), id: \.offset) { _, segment in
              switch segment {
              case .artifact(let artifact):
                ArtifactCardView(artifact: artifact) {
                  onOpenArtifact(artifact)
                }
              case .tools(let run):
                // Tools after the model spoke get their own row at the point they ran.
                if !lead.contains(run.id) {
                  MessageActivityRow(activity: inlineActivity(run.id)) {
                    presentedRow = run.id
                  }
                  .compositingGroup()
                  .modifier(FadeIn(animated: message.isStreaming))
                }
                ForEach(run.calls) { call in
                  EditToolCallView(call: call)
                }
              case .text(let text):
                SelectableMarkdownView(text: text)
              }
            }
          }
        } else if !message.text.isEmpty {
          SelectableMarkdownView(text: message.text)
        } else if isEmptyFinishedReply || isEmptyFailedReply {
          Text(isEmptyFailedReply ? "The reply failed." : "Couldn't generate a reply.")
            .font(.body)
            .foregroundStyle(.tertiary)
            .modifier(FadeIn(animated: message.isStreaming))
        }
      }

      // Why a reply failed shows in the composer (`conversations.failure`);
      // the bubble keeps only what the reply said before it.
      if message.record.state == .cancelled {
        Text("Stopped.")
          .font(.subheadline)
          .foregroundStyle(.secondary)
      }

      if !message.attachments.isEmpty {
        AttachmentCarouselView(attachments: message.attachments, side: 220, alignment: .leading)
          .frame(maxWidth: .infinity, alignment: .leading)
      }

      if showsControls {
        controls.modifier(FadeIn(animated: message.isStreaming))
      }
    }
    // Without this the reply hugs its text until the footer appears, and the
    // row centers a short streaming reply.
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  /// "Version 1", "Version 2"…, the shown one checked, as pre-KLF's menu.
  private var versionPicker: some View {
    Picker(
      "Versions",
      selection: Binding(
        get: { message.id },
        set: { onSelectVersion($0) }
      )
    ) {
      ForEach(Array(message.position.versions.enumerated()), id: \.element) { index, version in
        Text("Version \(index + 1)").tag(version)
      }
    }
    .pickerStyle(.inline)
  }

  private var controls: some View {
    HStack(spacing: 4) {
      if message.isStreaming {
        ProgressView()
          .controlSize(.small)
      }
      Button(action: copy) {
        Image(systemName: "square.on.square")
          .frame(width: 32, height: 32)
          .contentShape(Rectangle())
      }
      .accessibilityLabel("Copy")
      let isSpeaking = speaker.speaking == message.id
      Button {
        speaker.toggle(message.id, text: message.text)
      } label: {
        Image(systemName: isSpeaking ? "stop.circle" : "speaker.wave.2")
          .frame(width: 32, height: 32)
          .contentShape(Rectangle())
      }
      .disabled(message.text.isEmpty)
      .accessibilityLabel(isSpeaking ? "Stop reading" : "Read aloud")
      if message.position.hasAlternatives {
        Menu {
          versionPicker
        } label: {
          Image(systemName: "clock.arrow.circlepath")
            .frame(width: 32, height: 32)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Versions")
      }
      moreMenu
    }
    .font(.subheadline.weight(.medium))
    .foregroundStyle(.tertiary)
    .buttonStyle(.plain)
    .padding(.leading, -8)
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  /// The reply's "…" menu: when it was written, branching, the model it
  /// used, and retrying it.
  private var moreMenu: some View {
    Menu {
      Section(writtenAt) {
        // Branching a conversation into a new one has no HarmonyClient call yet.
        Button {
        } label: {
          Label("Branch in new chat", systemImage: "arrow.triangle.branch")
        }
        .disabled(true)
      }
      Section(usedModel.map { "Used \($0)" } ?? "") {
        Button(action: onRetry) {
          Label("Retry", systemImage: "arrow.trianglehead.2.clockwise")
        }
        .disabled(isBusy)
      }
    } label: {
      Image(systemName: "ellipsis")
        .frame(width: 32, height: 32)
        .contentShape(Rectangle())
    }
    .accessibilityLabel("More")
  }

  /// When the reply was written: "Today, 1:28 PM", "Yesterday, 9:02 AM", or
  /// the date for anything older.
  private var writtenAt: String {
    let date = Date(timeIntervalSince1970: Double(message.record.created) / 1000)
    let time = date.formatted(date: .omitted, time: .shortened)
    let calendar = Calendar.current
    if calendar.isDateInToday(date) { return "Today, \(time)" }
    if calendar.isDateInYesterday(date) { return "Yesterday, \(time)" }
    return date.formatted(date: .abbreviated, time: .shortened)
  }

  /// The display name of the model the reply ran on, from the catalog.
  private var usedModel: String? {
    guard let route = message.record.model?.v2 else { return nil }
    return app.catalog.providers.lazy
      .filter { $0.provider == route.provider }
      .flatMap(\.models)
      .first { $0.model == route.model }?
      .displayName ?? route.model
  }

  private var activityRow: some View {
    MessageActivityRow(activity: shownActivity) {
      presentedRow = Self.leadRow
    }
    // One layer, so the whole row fades in together.
    .compositingGroup()
    .modifier(FadeIn(animated: message.isStreaming))
  }

  // MARK: Activity

  private var showsActivityRow: Bool {
    !shownActivity.isEmpty && !(shownActivity.working && flight?.holdsThinking == true)
  }

  /// Whether at least one tool call ran, so the reply renders as segments.
  private var hasTools: Bool { !message.parts.isEmpty }

  private var shownActivity: MessageActivity {
    var shown = activity
    shown.working = shown.working || showsThinkingAtLeast
    return shown
  }

  private var segments: [MessageSegment] {
    hasTools ? MessageSegment.build(message) : []
  }

  /// The tool runs before the model first wrote text. They share the top row
  /// with the thinking; every later run gets a row of its own.
  private var leadRunIDs: Set<Int> {
    var ids: Set<Int> = []
    for segment in segments {
      if case .text = segment { break }
      if case .tools(let run) = segment { ids.insert(run.id) }
    }
    return ids
  }

  /// The id of the last tool run with its own row, which is the one still
  /// going while the reply streams.
  private var lastInlineRunID: Int? {
    let lead = leadRunIDs
    return segments.compactMap { segment -> Int? in
      if case .tools(let run) = segment, !lead.contains(run.id) { return run.id }
      return nil
    }.last
  }

  private var activity: MessageActivity {
    let thinking = message.thinking ?? ""
    var calls = message.parts
    if hasTools {
      let lead = leadRunIDs
      calls = segments.flatMap { segment -> [MessagePart] in
        if case .tools(let run) = segment, lead.contains(run.id) { return run.calls }
        return []
      }
    }
    let working =
      message.isStreaming && lastInlineRunID == nil
      && (!thinking.isEmpty || !calls.isEmpty || message.text.isEmpty)
    let shownThinking =
      message.isStreaming && thinking.count > 2_000 ? "...\n" + thinking.suffix(2_000) : thinking
    return MessageActivity(thinking: shownThinking, calls: calls, working: working)
  }

  private func inlineActivity(_ runID: Int) -> MessageActivity {
    let calls = segments.flatMap { segment -> [MessagePart] in
      if case .tools(let run) = segment, run.id == runID { return run.calls }
      return []
    }
    let working = message.isStreaming && runID == lastInlineRunID
    return MessageActivity(thinking: "", calls: calls, working: working)
  }

  /// A finished turn with no text and no tool output: the model returned
  /// nothing. Show it as a failure with a retry instead of a blank bubble.
  private var isEmptyFinishedReply: Bool {
    message.role == .assistant && message.record.state == .sent
      && message.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && message.parts.isEmpty
  }

  /// An older failed reply that said nothing (newer ones are not kept).
  private var isEmptyFailedReply: Bool {
    message.role == .assistant && message.record.state == .failed
      && message.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && message.parts.isEmpty
  }

  private func copy() {
    MessageClipboard.copy(message.text)
    toastCenter.show("Copied")
  }
}

import AlightUIOutsiderUI
import HarmonyClient
import HarmonyCore
import SwiftUI

/// One message of the conversation: the person's own bubble, or the
/// assistant's reply with its activity groups, text and artifact cards in the
/// order they happened, failure notes and controls.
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
  var isPrivateThread = false
  var focused = false
  var onReply: (() -> Void)?
  var showOriginal: ((String) -> Void)?
  /// Opens an action card's sheet in the Bot thread.
  var onBotAction: ((BotAction) -> Void)? = nil
  @State private var selecting = false

  @Environment(\.showBanner) private var showBanner
  @Environment(\.colorScheme) private var colorScheme
  @Environment(AppModel.self) private var app
  private var speaker: ReplySpeaker { .shared }
  @Environment(SendFlight.self) private var flight: SendFlight?

  /// The id of the activity group whose details are open.
  @State private var presentedGroup: Int?
  /// Thinking stays up a moment even when the reply starts at once.
  @State private var showsThinkingAtLeast = false
  var body: some View {
    Group {
      switch message.role {
      case .assistant:
        if isPrivateThread {
          botBubble.contextMenu { replyMenu }
        } else {
          assistantBubble
        }
      case .system: eventRows
      case .user: userBubble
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
    .sheet(isPresented: $selecting) {
      NavigationStack {
        ScrollView {
          Text(verbatim: message.text)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .navigationTitle("Select Text")
        .toolbar {
          ToolbarItem(placement: .confirmationAction) { Button("Done") { selecting = false } }
        }
      }
    }
    .sheet(
      isPresented: Binding(
        get: { presentedGroup != nil },
        set: { if !$0 { presentedGroup = nil } }
      )
    ) {
      if let id = presentedGroup {
        MessageActivitySheet(activity: activity(ofGroup: id, in: MessageSegment.build(message)))
      }
    }
  }

  @ViewBuilder
  private var replyMenu: some View {
    if let onReply { Button("Reply", systemImage: "arrowshape.turn.up.left", action: onReply) }
    if !message.text.isEmpty {
      Button("Copy", systemImage: "doc.on.doc", action: copy)
      Button("Select Text", systemImage: "text.cursor") { selecting = true }
      Button("Read Aloud", systemImage: "speaker.wave.2") { speaker.toggle(message.id, text: message.text) }
    }
  }

  // MARK: The person's message

  private var userBubble: some View {
    VStack(alignment: .trailing, spacing: messageDensity.bubbleInternalSpacing) {
      if let quote = message.record.quote {
        Button { showOriginal?(quote.message) } label: {
          HStack(spacing: 6) {
            Image(systemName: "arrowshape.turn.up.left")
            Text(verbatim: quote.excerpt).lineLimit(2).multilineTextAlignment(.leading)
          }
          .font(.footnote).foregroundStyle(.secondary)
          .padding(9).background(.quaternary, in: RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .disabled(showOriginal == nil)
        .accessibilityHint("Show original message")
      }
      if !message.attachments.isEmpty {
        AttachmentCarouselView(attachments: message.attachments)
          .frame(maxWidth: .infinity, alignment: .trailing)
      }
      if !message.text.isEmpty {
        userText
      }
    }
    .contextMenu {
      if isPrivateThread {
        replyMenu
      } else {
        Button(action: copy) { Label("Copy", systemImage: "doc.on.doc") }
        Button(action: onEdit) { Label("Edit", systemImage: "pencil") }
        if message.position.hasAlternatives {
          Menu { versionPicker } label: { Label("Versions", systemImage: "clock.arrow.circlepath") }
        }
      }
    }
  }

  private var userText: some View {
    HStack {
      Spacer(minLength: 28)
      // The person's own words, as typed or pasted. Markdown here turned a
      // pasted log into hundreds of nested texts and overflowed the stack.
      UserMessageText(
        id: message.id, text: message.text, padding: messageDensity.bubblePadding, fullyExpanded: focused,
        onColor: isPrivateThread ? .white : nil)
        .opacity(flight?.hides(message.id) == true ? 0 : 1)
        .alightSurface(level: .raised) {
          let hidden = flight?.hides(message.id) == true
          RoundedRectangle(cornerRadius: 22, style: .continuous)
            .fill(isPrivateThread ? Self.botThreadBlue : colorScheme == .dark ? Color.white : Color.black)
            .opacity(hidden ? 0 : 1)
            .animation(hidden ? nil : .easeOut(duration: 0.2), value: hidden)
        }
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .onGeometryChange(for: CGRect.self) {
          #if os(iOS)
            $0.frame(in: .named(SendFlight.contentSpaceName))
          #else
            $0.frame(in: .global)
          #endif
        } action: { frame in
          flight?.report(message.id, frame)
        }
    }
  }

  // MARK: Events

  /// A `system` message: events that arrived while the conversation was
  /// idle, or messages waiting for the running reply's next step
  /// (docs/DATA.md, Conversation events).
  private var eventRows: some View {
    let pending = message.id == ConversationModel.waitingMessagesID
    return VStack(alignment: .leading, spacing: messageDensity.bubbleInternalSpacing) {
      ForEach(Array(MessageSegment.build(events: message.parts).enumerated()), id: \.offset) { _, segment in
        switch segment {
        case .events(let events): ConversationEventRow(events: events)
        case .steer(let event): SteerBubble(text: event.text, isWaiting: pending, interrupts: event.isInterrupting)
        case .text, .artifact, .activity: EmptyView()
        }
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  // MARK: The assistant's reply

  /// The person's bubbles in the Bot thread, as in a text conversation.
  static let botThreadBlue = Color(red: 0.0, green: 0.6, blue: 0.98)

  /// The Bot texts like a person: its words as bubbles, one per paragraph,
  /// cards for what it made, and the typing dots while it writes. No
  /// thinking, tool activity, events or buttons; reply is a swipe or a
  /// long press.
  private var botBubble: some View {
    let segments = MessageSegment.build(message)
    let texts = segments.compactMap { segment -> String? in
      if case .text(let text) = segment { text } else { nil }
    }
    let artifacts = segments.compactMap { segment -> ArtifactView? in
      if case .artifact(let artifact) = segment { artifact } else { nil }
    }
    return VStack(alignment: .leading, spacing: 6) {
      if texts.isEmpty {
        if message.isStreaming { TypingIndicator() }
      } else {
        BotTextBubbles(
          text: texts.joined(separator: "\n\n"), streaming: message.isStreaming, fresh: message.isFreshArrival)
      }
      ForEach(Array(artifacts.enumerated()), id: \.offset) { _, artifact in
        ArtifactCardView(artifact: artifact) { onOpenArtifact(artifact) }
      }
      ForEach(Array(Self.offers(in: message).enumerated()), id: \.offset) { _, offer in
        BotActionCard(title: offer.label ?? offer.action.title, systemImage: offer.action.symbol) {
          onBotAction?(offer.action)
        }
      }
      if !message.attachments.isEmpty {
        AttachmentCarouselView(attachments: message.attachments, side: 220, alignment: .leading)
          .frame(maxWidth: .infinity, alignment: .leading)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  /// The cards the Bot offered in `message` with its `offer_action` tool.
  static func offers(in message: ChatMessage) -> [(action: BotAction, label: String?)] {
    message.parts.compactMap { part in
      guard part.tool == BotAction.offerTool, part.state == .completed else { return nil }
      // `offer_action` is newer than stored fields, so its calls always
      // carry them.
      var values: [String: String] = [:]
      for field in part.fields ?? [] { values[field.name] = field.value }
      guard let raw = values["action"], let action = BotAction(rawValue: raw) else { return nil }
      let label = values["label"].flatMap { $0.isEmpty ? nil : $0 }
      return (action, label)
    }
  }

  private var assistantBubble: some View {
    let segments = MessageSegment.build(message)
    let lead = leadActivity(segments)
    let showsLead = showsLeadRow(lead)
    return VStack(alignment: .leading, spacing: messageDensity.bubbleInternalSpacing) {
      // One slot for the first activity row, so it never changes place or
      // identity as the reply goes from waiting to thinking to text.
      if showsLead {
        leadRow(lead, group: Self.leadGroup(of: segments))
      }

      // A bare Thinking row gives its place to the reply text, so the bubble
      // never grows by both and shrinks back.
      if !showsLead || lead.hasDetails {
        if !segments.isEmpty {
          let leadID = Self.leadGroup(of: segments)?.id
          VStack(alignment: .leading, spacing: messageDensity.bubbleInternalSpacing) {
            ForEach(Array(segments.enumerated()), id: \.offset) { _, segment in
              switch segment {
              case .artifact(let artifact):
                ArtifactCardView(artifact: artifact) {
                  onOpenArtifact(artifact)
                }
              case .activity(let group):
                // Activity after the model wrote something gets its own row
                // at the point it happened.
                if group.id != leadID {
                  MessageActivityRow(activity: activity(ofGroup: group.id, in: segments)) {
                    presentedGroup = group.id
                  }
                  .compositingGroup()
                  .modifier(FadeIn(animated: message.isStreaming))
                }
                ForEach(group.calls) { call in
                  EditToolCallView(call: call)
                }
              case .text(let text):
                SelectableMarkdownView(text: text)
              case .events(let events):
                ConversationEventRow(events: events)
                  .modifier(FadeIn(animated: message.isStreaming))
              case .steer(let event):
                SteerBubble(text: event.text)
              }
            }
          }
        } else if isEmptyFinishedReply || isEmptyFailedReply {
          let failedLabel: String = {
            if let reason = message.record.failure?.trimmingCharacters(in: .whitespacesAndNewlines), !reason.isEmpty {
              return "Reply failed: \(reason)"
            }
            return "The reply failed."
          }()
          Text(isEmptyFailedReply ? failedLabel : "Couldn't generate a reply.")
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
      if !isPrivateThread, message.position.hasAlternatives {
        Menu {
          versionPicker
        } label: {
          Image(systemName: "clock.arrow.circlepath")
            .frame(width: 32, height: 32)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Versions")
      }
      if isPrivateThread {
        if let onReply {
          Button(action: onReply) {
            Image(systemName: "arrowshape.turn.up.left").frame(width: 32, height: 32).contentShape(Rectangle())
          }
          .accessibilityLabel("Reply")
        }
      } else {
        moreMenu
      }
    }
    .font(.subheadline.weight(.medium))
    .foregroundStyle(Color.primary.opacity(0.62))
    .buttonStyle(.plain)
    .padding(.leading, -8)
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  /// The reply's "…" menu: when it was written, branching, the model it
  /// used, and retrying it.
  private var moreMenu: some View {
    Menu {
      Section(writtenAt) {
        Button("Select Text", systemImage: "text.cursor") { selecting = true }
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

  /// The first activity row: the reply's first activity group, or a bare
  /// Thinking row while the reply has not shown anything yet.
  private func leadRow(_ activity: MessageActivity, group: MessageActivityGroup?) -> some View {
    MessageActivityRow(activity: activity) {
      presentedGroup = group?.id
    }
    // One layer, so the whole row fades in together.
    .compositingGroup()
    .modifier(FadeIn(animated: message.isStreaming))
  }

  // MARK: Activity

  /// Whether the first activity row shows: it has something to say, and a
  /// message still flying into place does not hold its Thinking back.
  private func showsLeadRow(_ lead: MessageActivity) -> Bool {
    !lead.isEmpty && !(lead.working && flight?.holdsThinking == true)
  }

  /// The reply's first segment when it is an activity group: the activity
  /// before the model wrote anything, which takes the first row.
  private static func leadGroup(of segments: [MessageSegment]) -> MessageActivityGroup? {
    guard case .activity(let group) = segments.first else { return nil }
    return group
  }

  /// The first row's activity. It is working while the reply streams and
  /// nothing came after it, and for a moment at the start even when the
  /// reply begins with text at once.
  private func leadActivity(_ segments: [MessageSegment]) -> MessageActivity {
    let group = Self.leadGroup(of: segments)
    let isLast = segments.isEmpty || (group != nil && segments.count == 1)
    var activity = MessageActivity(
      group: group, working: message.isStreaming && isLast, streaming: message.isStreaming)
    activity.working = activity.working || showsThinkingAtLeast
    return activity
  }

  /// The activity of the group `id`. It is working while the reply streams
  /// and the group is the last thing in it.
  private func activity(ofGroup id: Int, in segments: [MessageSegment]) -> MessageActivity {
    if id == Self.leadGroup(of: segments)?.id { return leadActivity(segments) }
    let group = segments.lazy.compactMap { segment -> MessageActivityGroup? in
      guard case .activity(let group) = segment, group.id == id else { return nil }
      return group
    }.first
    let isLast = group != nil && id == segments.count - 1
    return MessageActivity(group: group, working: message.isStreaming && isLast, streaming: message.isStreaming)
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
    showBanner("Copied")
  }
}

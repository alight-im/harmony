import HarmonyClient
import HarmonyCore
import SwiftUI

/// The sent text flying from the composer into its new bubble. Only the text
/// moves; the bubble appears where it sits once the text arrives.
///
/// The flight is driven by ``SendFlightOverlay``'s `.task(id: generation)`
/// through ``run()``, so no task is stored here.
@MainActor
@Observable
final class SendFlight {
  static let duration: TimeInterval = 0.5
  /// Where the composer draws its text inside the text view.
  static let textInset = CGSize(width: 6, height: 10)
  /// How far right of the straight line the path bows.
  static let bend: CGFloat = 70

  @ObservationIgnored var source: CGRect = .zero
  /// Turns a bubble frame, reported in its row's space, into window
  /// coordinates. The iOS list scrolls in UIKit, where SwiftUI's global
  /// frames go stale, so this is read live on every frame.
  @ObservationIgnored var toWindow: ((String, CGRect) -> CGRect)?
  #if os(iOS)
    /// Each message row's own space, which `toWindow` converts from.
    nonisolated static let contentSpaceName = "chat-content"
    static let bubbleSpace = CoordinateSpace.named(contentSpaceName)
  #else
    static let bubbleSpace = CoordinateSpace.global
  #endif
  private(set) var text: String?
  private(set) var padding: CGFloat = 0
  private(set) var landed = false
  /// Keeps the reply's Thinking row back until the text lands.
  private(set) var holdsThinking = false
  /// Counts launches; the overlay's task restarts for each.
  private(set) var generation = 0
  private var start: CGRect = .zero
  private var startedAt: Date?
  private var messageID: String?
  @ObservationIgnored private var known: Set<String> = []
  @ObservationIgnored private var bubbles: [String: CGRect] = [:]

  /// Starts a flight of `text`; `known` are the messages that existed before the send.
  func launch(_ text: String, known: Set<String>, messages: [ChatMessage], padding: CGFloat) {
    guard !text.isEmpty, source != .zero else { return }
    self.text = text
    self.known = known
    self.padding = padding
    messageID = nil
    startedAt = nil
    landed = false
    holdsThinking = true
    start = source.insetBy(dx: Self.textInset.width - padding, dy: Self.textInset.height - padding)
    generation += 1
    claim(messages)
  }

  /// Picks the new user message the flight lands in.
  func claim(_ messages: [ChatMessage]) {
    guard text != nil, messageID == nil,
      let id = messages.last(where: { $0.role == .user && !known.contains($0.id) })?.id
    else { return }
    messageID = id
  }

  /// Whether the bubble of `id` waits for the text to land.
  func hides(_ id: String) -> Bool { text != nil && id == messageID && !landed }

  /// A bubble reports where it sits, in ``bubbleSpace``.
  func report(_ id: String, _ bubble: CGRect) {
    bubbles[id] = bubble
  }

  /// Where the text is at `date`: on a curve from the composer to the
  /// bubble's current spot, easing out as it arrives.
  func rect(at date: Date) -> CGRect {
    guard let startedAt, let id = messageID, let bubble = bubbles[id] else { return start }
    let to = toWindow?(id, bubble) ?? bubble
    let linear = min(max(date.timeIntervalSince(startedAt) / Self.duration, 0), 1)
    let t = CGFloat(1 - pow(1 - linear, 3))
    let a = CGPoint(x: start.midX, y: start.midY)
    let b = CGPoint(x: to.midX, y: to.midY)
    let c = CGPoint(x: max(a.x, b.x) + Self.bend, y: (a.y + b.y) / 2)
    let u = 1 - t
    let x = u * u * a.x + 2 * u * t * c.x + t * t * b.x
    let y = u * u * a.y + 2 * u * t * c.y + t * t * b.y
    let width = start.width + (to.width - start.width) * t
    let height = start.height + (to.height - start.height) * t
    return CGRect(x: x - width / 2, y: y - height / 2, width: width, height: height)
  }

  /// Plays the current flight: waits for the bubble, flies, lands and clears.
  /// Returns early when a newer flight replaces this one.
  func run() async {
    guard text != nil else { return }
    let current = generation
    // Wait for the bubble to exist, giving up after three seconds.
    var waited = Duration.zero
    while !(messageID != nil && messageID.flatMap({ bubbles[$0] }) != nil) {
      guard waited < .seconds(3) else { return clear(current) }
      // Let the overlay draw once at the composer before it moves.
      await Task.sleepUnlessCancelled(for: .milliseconds(16))
      guard !Task.isCancelled, current == generation else { return }
      waited += .milliseconds(16)
    }
    startedAt = .now
    await Task.sleepUnlessCancelled(for: .seconds(Self.duration))
    guard !Task.isCancelled, current == generation else { return }
    // The text is already where the bubble draws it, so the swap is instant;
    // only the bubble's background fades in, in the bubble.
    holdsThinking = false
    landed = true
    await Task.sleepUnlessCancelled(for: .milliseconds(200))
    guard !Task.isCancelled, current == generation else { return }
    clear(current)
  }

  private func clear(_ generation: Int) {
    guard generation == self.generation else { return }
    text = nil
    messageID = nil
    startedAt = nil
    landed = false
    holdsThinking = false
  }
}

/// Draws the ``SendFlight`` over the chat.
struct SendFlightOverlay: View {
  var flight: SendFlight

  var body: some View {
    GeometryReader { geometry in
      let origin = geometry.frame(in: .global).origin
      if let text = flight.text, !flight.landed {
        TimelineView(.animation) { context in
          let rect = flight.rect(at: context.date)
          Text(verbatim: text)
            .font(.system(size: ChatTypography.bodySize))
            .lineSpacing(ChatTypography.lineSpacing)
            .fixedSize(horizontal: false, vertical: true)
            .padding(flight.padding)
            .frame(width: rect.width, height: rect.height, alignment: .topLeading)
            .position(x: rect.midX - origin.x, y: rect.midY - origin.y)
        }
      }
    }
    .allowsHitTesting(false)
    .task(id: flight.generation) { await flight.run() }
  }
}

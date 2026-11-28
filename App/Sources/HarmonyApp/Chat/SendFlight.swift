import HarmonyClient
import HarmonyCore
import SwiftUI

#if os(iOS)
  import UIKit
#endif

/// The sent text flying from the composer into its new bubble. Only the text
/// moves; the bubble appears where it sits once the text arrives.
///
/// The flight leaves at once: the composer drops back to an empty line
/// beneath the text while the text heads for its bubble, narrowing to the
/// bubble's width so it re-wraps on the way. Until the bubble exists (the
/// first message of a new chat waits on the server) it heads for where the
/// bubble will be (``predicted``), and it follows the real bubble as soon as
/// one is reported.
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
  /// The pictures flying with the text, each into its tile in the message.
  private(set) var images: [SendFlightImage] = []
  private(set) var padding: CGFloat = 0
  private(set) var landed = false
  /// Keeps the reply's Thinking row back until the text lands.
  private(set) var holdsThinking = false
  /// Counts launches; the overlay's task restarts for each.
  private(set) var generation = 0
  private var start: CGRect = .zero
  /// Where the bubble's text is expected before the bubble exists: right
  /// aligned with the composer's text, at the width the text wraps to in a
  /// bubble, a little above where it was typed.
  private var predicted: CGRect = .zero
  private var startedAt: Date?
  private var messageID: String?
  @ObservationIgnored private var known: Set<String> = []
  @ObservationIgnored private var bubbles: [String: CGRect] = [:]
  /// Where each picture leaves from: its composer thumbnail, or, for the
  /// second hop, where it waited.
  @ObservationIgnored private var imageStarts: [String: CGRect] = [:]
  /// Each picture's tile in the message, as its tile reports it.
  @ObservationIgnored private var imageTiles: [String: CGRect] = [:]

  /// Starts a flight of `text` and `images`; `known` are the messages that
  /// existed before the send.
  func launch(
    _ text: String, images: [SendFlightImage] = [], known: Set<String>, messages: [ChatMessage], padding: CGFloat
  ) {
    guard !text.isEmpty || !images.isEmpty, source != .zero else { return }
    self.text = text
    self.images = images
    imageStarts = Dictionary(images.map { ($0.id, $0.start) }, uniquingKeysWith: { first, _ in first })
    imageTiles = [:]
    self.known = known
    self.padding = padding
    messageID = nil
    startedAt = nil
    landed = false
    holdsThinking = true
    start = source.insetBy(dx: Self.textInset.width - padding, dy: Self.textInset.height - padding)
    predicted = Self.predictedRect(for: text, from: start, padding: padding)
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

  /// Whether the picture `id`'s tile waits for its flying copy to land.
  func hidesImage(_ id: String) -> Bool { !landed && images.contains { $0.id == id } }

  /// A picture's tile reports where it sits, in ``bubbleSpace``.
  func reportImage(_ id: String, _ tile: CGRect) {
    imageTiles[id] = tile
  }

  /// The side of a picture's tile in a message (``AttachmentCarouselView``).
  static let tileSide: CGFloat = 120

  /// Where picture `index` is expected before its tile exists: the message's
  /// row of tiles, right aligned above the expected text.
  private func predictedImageRect(_ index: Int) -> CGRect {
    let fromEnd = CGFloat(images.count - 1 - index)
    let x = predicted.maxX - Self.tileSide - fromEnd * (Self.tileSide + 8)
    let y = predicted.minY - 8 - Self.tileSide
    return CGRect(x: x, y: y, width: Self.tileSide, height: Self.tileSide)
  }

  /// Where picture `image` is at `date`, on the text's timing: from its
  /// composer thumbnail to its tile (or where its tile is expected).
  func imageRect(_ image: SendFlightImage, at date: Date) -> CGRect {
    let from = imageStarts[image.id] ?? image.start
    guard let startedAt else { return from }
    let index = images.firstIndex { $0.id == image.id } ?? 0
    let to = imageTiles[image.id].map { toWindow?(image.id, $0) ?? $0 } ?? predictedImageRect(index)
    let linear = min(max(date.timeIntervalSince(startedAt) / Self.duration, 0), 1)
    let t = CGFloat(1 - pow(1 - linear, 3))
    return CGRect(
      x: from.minX + (to.minX - from.minX) * t, y: from.minY + (to.minY - from.minY) * t,
      width: from.width + (to.width - from.width) * t, height: from.height + (to.height - from.height) * t)
  }

  /// A bubble reports where it sits, in ``bubbleSpace``. Only the person's
  /// own bubbles report, so one that did not exist before the send is the
  /// text's: it is claimed here as well as from the list, since a new chat's
  /// list is first built with the message already in it and never sees the
  /// count change ``claim(_:)`` waits for.
  func report(_ id: String, _ bubble: CGRect) {
    bubbles[id] = bubble
    if text != nil, messageID == nil, !known.contains(id) { messageID = id }
  }

  /// How much narrower than the composer's text a bubble's text wraps: the
  /// list keeps 28 points clear on the bubble's leading side.
  static let bubbleLeadingClearance: CGFloat = 28
  /// How far above where it was typed the text is expected to land when
  /// the bubble is not known yet.
  static let predictedRise: CGFloat = 48

  /// The predicted bubble text frame for `text` leaving `start`.
  private static func predictedRect(for text: String, from start: CGRect, padding: CGFloat) -> CGRect {
    let maxWidth = max(start.width - bubbleLeadingClearance, 1)
    #if os(iOS)
      let natural = (text as NSString).boundingRect(
        with: CGSize(width: maxWidth - 2 * padding, height: .greatestFiniteMagnitude),
        options: [.usesLineFragmentOrigin, .usesFontLeading],
        attributes: [.font: UIFont.systemFont(ofSize: ChatTypography.bodySize)],
        context: nil
      ).width
      let width = min(ceil(natural) + 2 * padding, maxWidth)
    #else
      let width = maxWidth
    #endif
    return CGRect(x: start.maxX - width, y: start.minY - predictedRise, width: width, height: start.height)
  }

  /// Where the text is headed: its bubble once reported, else where the
  /// bubble is expected.
  private func target() -> CGRect {
    guard let id = messageID, let bubble = bubbles[id] else { return predicted }
    return toWindow?(id, bubble) ?? bubble
  }

  /// Whether the text's bubble has been reported.
  private var hasBubble: Bool { messageID.flatMap { bubbles[$0] } != nil }

  /// Where the text is at `date`: on a curve from the composer to the
  /// bubble's current spot, easing out as it arrives. The text hangs from
  /// the rect's top-left corner and wraps at its width.
  func rect(at date: Date) -> CGRect {
    guard let startedAt else { return start }
    let to = target()
    let linear = min(max(date.timeIntervalSince(startedAt) / Self.duration, 0), 1)
    let t = CGFloat(1 - pow(1 - linear, 3))
    // The trailing edge travels the curve (text is right-aligned in its
    // bubble), so narrowing pulls the leading edge in as the text re-wraps.
    let a = CGPoint(x: start.maxX, y: start.minY)
    let b = CGPoint(x: to.maxX, y: to.minY)
    let c = CGPoint(x: max(a.x, b.x) + Self.bend, y: (a.y + b.y) / 2)
    let u = 1 - t
    let x = u * u * a.x + 2 * u * t * c.x + t * t * b.x
    let y = u * u * a.y + 2 * u * t * c.y + t * t * b.y
    let width = start.width + (to.width - start.width) * t
    let height = start.height + (to.height - start.height) * t
    return CGRect(x: x - width, y: y, width: width, height: height)
  }

  /// How long the text may wait where its bubble is expected for the real
  /// bubble; past that it clears and the bubble simply appears.
  static let bubbleWait: Duration = .seconds(4)

  /// Plays the current flight: flies at once, lands in the bubble and
  /// clears. When the bubble is only reported after the flight arrived where
  /// it was expected, a second, shorter hop takes the text into it. Returns
  /// early when a newer flight replaces this one; a cancelled flight clears
  /// itself, so its text never stays drawn.
  func run() async {
    guard text != nil else { return }
    let current = generation
    // Let the overlay draw once at the composer before it moves.
    await Task.sleepUnlessCancelled(for: .milliseconds(16))
    guard !Task.isCancelled else { return clear(current) }
    guard current == generation else { return }
    startedAt = .now
    await Task.sleepUnlessCancelled(for: .seconds(Self.duration))
    guard !Task.isCancelled else { return clear(current) }
    guard current == generation else { return }
    if !hasBubble {
      var waited = Duration.zero
      while !hasBubble {
        guard waited < Self.bubbleWait else { return clear(current) }
        await Task.sleepUnlessCancelled(for: .milliseconds(16))
        guard !Task.isCancelled else { return clear(current) }
        guard current == generation else { return }
        waited += .milliseconds(16)
      }
      // From where it waited into the bubble.
      start = predicted
      for (index, image) in images.enumerated() { imageStarts[image.id] = predictedImageRect(index) }
      startedAt = .now
      await Task.sleepUnlessCancelled(for: .seconds(Self.duration))
      guard !Task.isCancelled else { return clear(current) }
      guard current == generation else { return }
    }
    // The text is already where the bubble draws it, so the swap is instant;
    // only the bubble's background fades in, in the bubble.
    holdsThinking = false
    landed = true
    await Task.sleepUnlessCancelled(for: .milliseconds(200))
    guard current == generation else { return }
    clear(current)
  }

  private func clear(_ generation: Int) {
    guard generation == self.generation else { return }
    text = nil
    images = []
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
          ZStack(alignment: .topLeading) {
            ForEach(flight.images) { image in
              let rect = flight.imageRect(image, at: context.date)
              Image(decorative: image.image, scale: 1)
                .resizable()
                .scaledToFill()
                .frame(width: rect.width, height: rect.height)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .offset(x: rect.minX - origin.x, y: rect.minY - origin.y)
            }
            if !text.isEmpty {
              let rect = flight.rect(at: context.date)
              Text(verbatim: text)
                .font(.system(size: ChatTypography.bodySize))
                .lineSpacing(ChatTypography.lineSpacing)
                .fixedSize(horizontal: false, vertical: true)
                .padding(flight.padding)
                .frame(width: rect.width, alignment: .topLeading)
                .fixedSize(horizontal: false, vertical: true)
                .offset(x: rect.minX - origin.x, y: rect.minY - origin.y)
            }
          }
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
      }
    }
    .allowsHitTesting(false)
    .task(id: flight.generation) { await flight.run() }
  }
}

import Synchronization

/// The one way a subscription's snapshots reach what screens read. Each
/// subscription has its own.
///
/// The app says how a change moves (``show``); without it, as in tools and
/// tests, every change is set plainly.
@MainActor
public final class LiveSnapshots {
  /// Sets a change, moving as `LiveChange` says. The app's.
  public static var show: @MainActor (LiveChange, () -> Void) -> Void = { _, set in set() }
  public static var reducesMotion = false
  public static var isOnScreen = true

  /// When this device last wrote something.
  nonisolated private static let written = Mutex<ContinuousClock.Instant?>(nil)
  /// How long after a write a snapshot counts as the answer to a tap.
  nonisolated private static let answer: Duration = .milliseconds(500)

  nonisolated static func noteWrite() {
    written.withLock { $0 = .now }
  }

  private var hasSynced = false
  private var shown: [LiveRow] = []
  private var last: ContinuousClock.Instant?
  /// The newest snapshot waiting for its window to end.
  private var waiting: (rows: [LiveRow], isSynced: Bool, set: @MainActor () -> Void)?
  private var timer: Task<Void, Never>?

  public init() {}

  /// Sets a snapshot with `set`, at once or, when snapshots come faster than
  /// ``LiveChange/window``, at the end of the window with the newest.
  public func apply(_ rows: [LiveRow], isSynced: Bool, _ set: @escaping @MainActor () -> Void) {
    waiting = (rows, isSynced, set)
    let now = ContinuousClock.now
    let sinceLast = last.map { $0.duration(to: now) }
    let change = decide(rows, sinceLast: sinceLast)
    guard change == .late, let sinceLast else {
      perform(change)
      return
    }
    guard timer == nil else { return }
    timer = Task { [weak self] in
      do { try await Task.sleep(for: LiveChange.window - sinceLast) } catch { return }
      guard let self, let waiting else { return }
      perform(decide(waiting.rows, sinceLast: nil))
    }
  }

  private func decide(_ rows: [LiveRow], sinceLast: Duration?) -> LiveChange {
    let written = Self.written.withLock { $0 }
    return LiveChange.decide(
      hasSynced: hasSynced, changed: LiveChange.changed(from: shown, to: rows), sinceLast: sinceLast,
      wasTapped: written.map { $0.duration(to: .now) < Self.answer } ?? false,
      reducesMotion: Self.reducesMotion, isOnScreen: Self.isOnScreen)
  }

  private func perform(_ change: LiveChange) {
    guard let waiting else { return }
    self.waiting = nil
    timer?.cancel()
    timer = nil
    shown = waiting.rows
    hasSynced = hasSynced || waiting.isSynced
    last = .now
    Self.show(change, waiting.set)
  }
}

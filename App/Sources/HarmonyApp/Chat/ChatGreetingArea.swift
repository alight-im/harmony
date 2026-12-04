import SwiftUI
#if os(iOS)
  import Combine
#endif

/// Centers the new-chat greeting between the header and the docked
/// composer's top edge, following the composer as the keyboard moves it.
struct ChatGreetingArea<Content: View>: View {
  @Environment(DockedComposerMetrics.self) private var metrics
  let dock: ComposerDockLink
  @ViewBuilder var content: Content
  /// The composer's top edge in window coordinates, once the dock reports it.
  @State private var composerTop: CGFloat?

  #if os(iOS)
    @State private var trackingUntil: Date?
  #endif

  var body: some View {
    GeometryReader { geometry in
      #if os(iOS)
        TimelineView(.animation(paused: trackingUntil == nil)) { _ in
          greeting(in: geometry, above: trackingUntil == nil ? composerTop : dock.presentedTop)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { note in
          let duration = (note.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? NSNumber)?.doubleValue ?? 0
          trackingUntil = duration > 0 ? Date().addingTimeInterval(duration) : nil
        }
        .task(id: trackingUntil) {
          guard let until = trackingUntil else { return }
          do {
            try await Task.sleep(for: .seconds(max(0, until.timeIntervalSinceNow)))
          } catch {
            if Task.isCancelled { return }
            trackingUntil = nil
            return
          }
          if !Task.isCancelled, until == trackingUntil { trackingUntil = nil }
        }
      #else
        greeting(in: geometry, above: composerTop)
      #endif
    }
    .onAppear {
      let position = $composerTop
      dock.onGreetingMove = { position.wrappedValue = $0 }
    }
    .onDisappear { dock.onGreetingMove = nil }
  }

  private func greeting(in geometry: GeometryProxy, above edge: CGFloat?) -> some View {
    let frame = geometry.frame(in: .global)
    let center = metrics.toolbarRowCenter ?? (metrics.resolvedTopInset + DockedComposerMetrics.toolbarRowOffset)
    let top = max(geometry.safeAreaInsets.top, center + 22 - frame.minY)
    let bottom = min((edge ?? frame.maxY - 120) - frame.minY, geometry.size.height)
    return content.position(x: geometry.size.width / 2, y: (top + max(bottom, top)) / 2)
  }
}

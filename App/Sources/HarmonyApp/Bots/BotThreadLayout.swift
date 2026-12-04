import HarmonyClient
import SwiftUI

/// The same dock as Chat and Work. The transcript and focused reply end
/// above the actual top of the dock, including during keyboard drags.
struct BotThreadLayout<Content: View>: View {
  let model: ConversationModel
  let name: String
  let reply: ChatMessage?
  var enabled = true
  @Binding var sending: Bool
  let onAccepted: () -> Void
  @ViewBuilder var content: (CGFloat) -> Content
  @State private var dock = ComposerDockLink()
  @State private var top: CGFloat?

  var body: some View {
    GeometryReader { proxy in
      let width = min(max(1, proxy.size.width - 44), 720)
      let bottom = proxy.frame(in: .global).maxY
      let cover = max(0, bottom - (top ?? bottom - 120))
      content(width)
        .frame(width: width)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.bottom, enabled ? cover + 8 : 0)
    }
    #if os(iOS)
      .ignoresSafeArea(.container, edges: .bottom)
      .overlay { if enabled { composer } }
      .ignoresSafeArea(.keyboard)
      .onAppear { dock.onMove = { top = $0 } }
      .onDisappear { dock.onMove = nil }
    #else
      .safeAreaInset(edge: .bottom) { if enabled { composer } }
    #endif
  }

  private var composer: some View {
    DockedComposer(
      model: model, dock: dock, onAccepted: onAccepted,
      placeholder: reply == nil ? "Message \(name)" : "Reply",
      permanentThread: true, replyingTo: reply?.id,
      onSendingChange: { sending = $0 })
  }
}

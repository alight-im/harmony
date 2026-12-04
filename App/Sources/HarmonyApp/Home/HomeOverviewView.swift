import AlightUIOutsiderUI
import SwiftUI

/// The Home landing page, with a greeting for the local hour and a chat entry point.
struct HomeOverviewView: View {
  @Environment(AppModel.self) private var app
  @Environment(\.openSidebar) private var openSidebar
  #if os(iOS)
    @State private var dictation = ComposerDictation()
    @State private var wantsDictation = false
  #endif
  @State private var draft = ""

  var body: some View {
    NavigationStack {
      TimelineView(.periodic(from: Calendar.current.dateInterval(of: .hour, for: .now)?.start ?? .now, by: 3600)) { context in
        let greeting = Self.greeting(at: context.date)
        VStack(spacing: 5) {
          Text(greeting.title)
          Text(greeting.prompt)
            .foregroundStyle(.secondary)
        }
        .font(.title3)
        .multilineTextAlignment(.center)
        .padding(.horizontal, 24)
        .accessibilityElement(children: .combine)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .safeAreaInset(edge: .bottom, spacing: 0) {
        askBar
          .padding(.horizontal, 24)
          .padding(.bottom, DockedComposerMetrics.tabBarSpacing)
      }
      .alightSurface(.page)
      .toolbar {
        ToolbarItem(placement: .sidebarButton) {
          Button { openSidebar() } label: { SidebarGlyph().reportsToolbarButtonRow() }
            .accessibilityLabel("Open sidebar")
        }
        #if os(iOS)
          ToolbarItem(placement: .primaryAction) { microphone("waveform") }
        #endif
      }
      #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: wantsDictation) {
          guard wantsDictation else { return }
          await dictation.start(after: draft) { draft = $0 }
          if Task.isCancelled { dictation.stop() }
          if !dictation.isListening { wantsDictation = false }
        }
        .onChange(of: dictation.isListening) { _, listening in
          if !listening { wantsDictation = false }
        }
        .onDisappear {
          wantsDictation = false
          dictation.stop()
        }
        .errorBanner(dictation.failure)
      #endif
    }
  }

  private var askBar: some View {
    HStack(spacing: 0) {
      Button(action: openChat) {
        HStack(spacing: 0) {
          Image(systemName: "plus")
            .font(.title3.weight(.medium))
            .frame(width: 44, height: 44)
          Text(draft.isEmpty ? "Ask Harmony" : draft)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
      }
      #if os(iOS)
        microphone("mic").frame(width: 44)
      #else
        Color.clear.frame(width: 44, height: 44)
      #endif
    }
    .buttonStyle(.plain)
    .frame(minHeight: 46)
    .composerGlass(radius: 23, resting: true)
  }

  #if os(iOS)
    private func microphone(_ symbol: String) -> some View {
      Button {
        if wantsDictation {
          wantsDictation = false
          dictation.stop()
        } else {
          wantsDictation = true
        }
      } label: {
        Image(systemName: wantsDictation ? "stop.fill" : symbol)
          .font(.title3.weight(.semibold))
          .frame(minWidth: 32, minHeight: 44)
      }
      .accessibilityLabel(wantsDictation ? "Stop dictation" : "Dictate a message")
    }
  #endif

  private func openChat() {
    app.mode = .chat
    if draft.isEmpty { app.startNewConversation() } else { app.startNewConversation(draft: draft) }
  }

  private static func greeting(at date: Date) -> (title: String, prompt: String) {
    switch Calendar.current.component(.hour, from: date) {
    case 5..<12: ("Morning, sunshine ☀️", "What’s first on your list?")
    case 12..<17: ("Good afternoon 🌤️", "What’s on your mind today?")
    case 17..<22: ("Evening’s here 🌆", "What are you thinking about?")
    default: ("Up late? 🌙", "What’s on your mind tonight?")
    }
  }
}

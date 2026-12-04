import HarmonyCore
import SwiftUI

extension EnvironmentValues {
  /// Namespace for the springboard-like liquid-glass zoom transition from the
  /// sidebar profile icon into full-screen Settings.
  @Entry var settingsZoomNamespace: Namespace.ID? = nil
}

/// Anchors presentations at the window root so they cover both the sidebar
/// and the page. On iPhone, Settings opens from the sidebar profile button.
struct ShellPresentationHost: View {
  @Binding var presentation: ShellPresentation?
  let settingsZoomNamespace: Namespace.ID
  /// Shows what search picked once the sidebar has closed.
  let navigate: (PendingNavigation) -> Void

  var body: some View {
    ZStack {
      if case .conversation(let conversation, _) = presentation {
        anchor.conversationPrompts(for: conversation, prompt: conversationPrompt(for: conversation))
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .allowsHitTesting(false)
    .accessibilityHidden(true)
    #if os(iOS)
      .fullScreenCover(isPresented: Platform.isPhone ? isPresented(.settings) : .constant(false)) {
        SettingsView { presentation = nil }
          .navigationTransition(.zoom(sourceID: "harmony.settings.profile", in: settingsZoomNamespace))
      }
      .fullScreenCover(isPresented: isPresented(.search)) { search }
    #else
      .sheet(isPresented: isPresented(.search)) { search.frame(minWidth: 560, minHeight: 520) }
    #endif
  }

  /// A view for the conversation prompts to hang from.
  private var anchor: some View {
    Color.clear.frame(width: 0, height: 0)
  }

  private var search: some View {
    SearchScreen { destination in
      presentation = nil
      navigate(destination)
    }
  }

  private func isPresented(_ kind: ShellPresentation) -> Binding<Bool> {
    Binding(
      get: { presentation == kind },
      set: { if !$0, presentation == kind { presentation = nil } })
  }

  /// The prompt asked for `conversation`, cleared when it closes.
  private func conversationPrompt(for conversation: ConversationRecord) -> Binding<ConversationPrompt?> {
    Binding(
      get: {
        if case .conversation(_, let prompt) = presentation { prompt } else { nil }
      },
      set: { prompt in
        if let prompt {
          presentation = .conversation(conversation, prompt)
        } else if case .conversation = presentation {
          presentation = nil
        }
      })
  }
}

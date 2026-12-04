import HarmonyCore
import SwiftUI

/// Presents the shell's ``ShellPresentation`` from the shell's root view, so
/// the system draws it over the whole window: a sheet dims and recedes the
/// sidebar and the page together, and a sheet's own pull-down works as in
/// every system sheet.
///
/// It draws nothing and takes no touches; it only has to sit in the root
/// hosting controller, where the presentations it carries are made from.
struct ShellPresentationHost: View {
  @Binding var presentation: ShellPresentation?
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
    // Settings is a page sheet, as `AlightSettings` is made to be: pulled
    // down from its top while its list is scrolled to the top, it follows
    // the finger and closes, as system sheets do.
    .sheet(isPresented: Platform.isPhone ? isPresented(.settings) : .constant(false)) {
      SettingsView { presentation = nil }
    }
    #if os(iOS)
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

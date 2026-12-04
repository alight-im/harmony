import AlightUIOutsiderUI
import Foundation
import HarmonyClient
import HarmonyCore
import SwiftUI

/// Harmony Paper (PAPER.md): Home and the pages opened from it, as a stack
/// in a compact width and two columns in a regular one, on the main surface
/// or in a chat's sheet.
struct PaperScreen: View {
  let navigation: PaperNavigation
  /// Whether Paper is in a chat's sheet (PAPER.md, Paper in chats).
  var isInSheet = false
  var pushedPage: String?
  @Environment(AppModel.self) private var app
  @Environment(\.horizontalSizeClass) private var sizeClass

  @Environment(\.dismiss) private var dismiss
  @Environment(\.popMoreDestination) private var popMore

  private var library: PaperLibrary { app.paper }
  private var isCompact: Bool { isInSheet || sizeClass == .compact }

  var body: some View {
    Group {
      if let pushedPage {
        PaperPageView(pageID: pushedPage, navigation: navigation, library: library, onAskAI: askAI)
      } else if isCompact, popMore != nil, !isInSheet {
        home
      } else if isCompact {
        stack
      } else {
        columns
      }
    }
    .task(id: ObjectIdentifier(library.model)) {
      while !Task.isCancelled {
        await library.model.run()
        guard !Task.isCancelled else { break }
        do { try await Task.sleep(for: .seconds(3)) } catch { break }
        library.model.dismissFailure()
      }
    }
    .onChange(of: library.pages.first?.owner, initial: true) { library.loadPreferences() }
    .onChange(of: isCompact, initial: true) { _, compact in navigation.adapt(toCompact: compact) }
    .onChange(of: library.failure) { _, failure in
      guard let failure else { return }
      showBanner(.error(failure))
      library.failure = nil
    }
  }

  @Environment(\.showBanner) private var showBanner

  private var stack: some View {
    NavigationStack(path: Bindable(navigation).path) {
      home
        .navigationDestination(for: String.self) { page in
          PaperPageView(pageID: page, navigation: navigation, library: library, onAskAI: askAI)
        }
    }
  }

  private var columns: some View {
    HStack(spacing: 0) {
      NavigationStack { home }
        .frame(width: 320)
      Divider().ignoresSafeArea()
      NavigationStack(path: Bindable(navigation).path) {
        ContentUnavailableView("No Page Open", systemImage: "doc.text")
          .navigationDestination(for: String.self) { page in
            PaperPageView(pageID: page, navigation: navigation, library: library, onAskAI: askAI)
          }
      }
      .frame(maxWidth: .infinity)
    }
  }

  private var home: some View {
    PaperHomeView(navigation: navigation, library: library, isInSheet: isInSheet)
  }

  /// Ask AI (PAPER.md, Ask AI): a new chat with an empty composer (every
  /// chat already has the page tools, so nothing is mentioned), with the
  /// page attached as a page card when asked from one.
  private func askAI(_ page: PageRecord?) {
    if isInSheet { dismiss() } else { popMore?() }
    app.mode = .chat
    app.startNewConversation(draft: "", attaching: page.map { [PaperPageAttachment.attachment(for: $0)] } ?? [])
  }
}

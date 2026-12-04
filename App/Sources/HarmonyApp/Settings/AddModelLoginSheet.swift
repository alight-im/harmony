import Foundation
import HarmonyCore
import AlightUIOutsiderUI
import SwiftUI

/// Lets someone pick a provider to link: a subscription to sign in to, or an
/// API key to add. A search bar filters the providers; the popular ones come
/// first.
struct AddModelLoginSheet: View {
  @Environment(\.dismiss) private var dismiss
  @State private var search = ""

  let onSignIn: (ModelLoginProvider) -> Void
  let onSaveKey: (ModelLoginKey) async throws -> Void

  /// Half height for the providers; a key form needs the keyboard room.
  @State private var detent = PresentationDetent.medium

  /// The providers offered first.
  static let popular: [ModelLoginProvider] = [.openai, .claude, .openRouter, .nvidiaNIM]

  var body: some View {
    NavigationStack {
      providerPicker
        .navigationTitle("Add Model Login")
        #if os(iOS)
          .navigationBarTitleDisplayMode(.inline)
        #endif
        .searchable(text: $search, prompt: "Search providers")
        .toolbar {
          ToolbarItem(placement: .cancellationAction) {
            Button("Cancel", role: .cancel) { dismiss() }
          }
        }
    }
    #if os(iOS)
      .presentationDetents([.medium, .large], selection: $detent)
    #endif
  }

  /// The providers matching the search, in the popular order.
  private var matching: [ModelLoginProvider] {
    let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !query.isEmpty else { return Self.popular }
    return Self.popular.filter {
      $0.title.localizedStandardContains(query) || $0.subtitle.localizedStandardContains(query)
    }
  }

  /// The providers as list rows: a sign-in provider starts its sign-in once
  /// the sheet closes; an API-key provider pushes its key form.
  private var providerPicker: some View {
    SheetList {
      Section {
        ForEach(matching) { provider in
          if provider.usesAPIKey {
            NavigationLink {
              ModelLoginKeyPage(provider: provider, detent: $detent, onSave: onSaveKey) { dismiss() }
            } label: {
              ProviderLoginOption(provider: provider)
            }
          } else {
            Button {
              onSignIn(provider)
              dismiss()
            } label: {
              HStack {
                ProviderLoginOption(provider: provider)
                Spacer(minLength: 8)
                Image(systemName: "arrow.up.forward.app")
                  .foregroundStyle(.tertiary)
                  .accessibilityHidden(true)
              }
            }
            .tint(.primary)
          }
        }
      } header: {
        Text("Popular")
      } footer: {
        Text("Sign in with a subscription, or add an API key.")
      }
    }
    .overlay {
      if matching.isEmpty { ContentUnavailableView.search(text: search) }
    }
  }
}

/// One row of the provider list: its mark, name and how it links.
struct ProviderLoginOption: View {
  let provider: ModelLoginProvider

  var body: some View {
    HStack(spacing: 14) {
      ProviderLoginMark(provider: provider)
      VStack(alignment: .leading, spacing: 3) {
        Text(provider.title)
          .font(.body.weight(.semibold))
          .foregroundStyle(.primary)
        Text(provider.subtitle)
          .font(.subheadline)
          .foregroundStyle(.secondary)
      }
    }
    .padding(.vertical, 2)
  }
}

extension ModelLoginProvider {
  /// How the provider links, shown under its name.
  var subtitle: String {
    switch self {
    case .openai: "OpenAI subscription"
    case .claude: "Claude subscription"
    case .nvidiaNIM, .openRouter: "API key"
    case .devin: "Devin subscription · internal developers"
    }
  }
}

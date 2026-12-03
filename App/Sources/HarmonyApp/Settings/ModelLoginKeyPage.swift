import Foundation
import HarmonyCore
import AlightUI
import SwiftUI

/// Adds an API key for an API-key provider (NVIDIA NIM, OpenRouter): an
/// optional name and the key (docs/DATA.md, Model logins).
struct ModelLoginKeyPage: View {
  let provider: ModelLoginProvider
  @Binding var detent: PresentationDetent
  let onSave: (ModelLoginKey) async throws -> Void
  let onSaved: () -> Void

  @State private var apiKey = ""
  @State private var label = ""
  @State private var failure: String?
  @State private var isSaving = false

  var body: some View {
    SheetForm {
      Section {
        HStack(spacing: 14) {
          ProviderLoginMark(provider: provider)
          VStack(alignment: .leading, spacing: 4) {
            Text(headline)
              .font(.headline)
            Text(explanation)
              .font(.subheadline)
              .foregroundStyle(.secondary)
              .fixedSize(horizontal: false, vertical: true)
          }
        }
        .padding(.vertical, 4)
      }

      Section {
        TextField("Name (optional)", text: $label)
        SecureField("\(provider.title) API key", text: $apiKey)
      } header: {
        Text("API key")
      } footer: {
        Text("The key is kept with your account and used for \(provider.title) requests.")
      }

      if let keysPage {
        Section {
          Link(destination: keysPage) {
            Label("Get a \(provider.title) API key", systemImage: "arrow.up.right.square")
          }
        }
      }
    }
    .navigationTitle(provider.title)
    #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
    #endif
    .navigationBarBackButtonHidden(isSaving)
    .toolbar {
      ToolbarItem(placement: .confirmationAction) {
        Button {
          save()
        } label: {
          if isSaving { ProgressView() } else { Text("Add") }
        }
        .disabled(isSaving || apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      }
    }
    .alert(
      "Couldn't add \(provider.title)",
      isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } }),
      presenting: failure
    ) { _ in
      Button("OK", role: .cancel) {}
    } message: { message in
      Text(message)
    }
    .onAppear { detent = .large }
  }

  private var headline: String {
    switch provider {
    case .openRouter: "Use OpenRouter models"
    case .devin: "Use your Devin subscription"
    default: "Use NVIDIA-hosted models"
    }
  }

  private var explanation: String {
    switch provider {
    case .openRouter: "Connect your OpenRouter API key to run the models it routes."
    case .devin:
      "Paste the session token from the Devin CLI (`devin auth login`, stored in ~/.local/share/devin/credentials.toml), or a `cog_` API key on a Devin team plan. Available only to Alight internal developers."
    default: "Connect your NVIDIA API Catalog key to run NIM models."
    }
  }

  /// Where the provider hands out keys.
  private var keysPage: URL? {
    switch provider {
    case .openRouter: URL(string: "https://openrouter.ai/settings/keys")
    case .nvidiaNIM: URL(string: "https://build.nvidia.com")
    case .devin: URL(string: "https://docs.devin.ai/cli")
    case .claude, .openai: nil
    }
  }

  private func save() {
    let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !key.isEmpty else { return }
    isSaving = true
    Task {
      do {
        try await onSave(
          ModelLoginKey(
            provider: provider, apiKey: key, label: label,
            at: Int64(Date().timeIntervalSince1970 * 1000)))
        onSaved()
      } catch {
        failure = error.localizedDescription
      }
      isSaving = false
    }
  }
}

import AlightAccount
import AlightUIOutsiderUI
import SwiftUI
import Logging

struct AccountDetails: View {
  let user: HarmonyUser
  @State private var draft: String?
  @State private var saving = false
  @State private var failure: String?
  @Environment(\.dismiss) private var dismiss

  static func badge(for plan: String?) -> String? {
    switch plan?.lowercased() {
    case "team": "Team"
    case "business": "Business"
    default: nil
    }
  }

  private var storedName: String { user.displayName == user.email ? "" : user.displayName }
  private var name: String { (draft ?? storedName).trimmingCharacters(in: .whitespacesAndNewlines) }

  var body: some View {
    Form {
      Section {
        if user.organization == nil {
          LabeledContent("Name") {
            TextField("Name", text: Binding(get: { draft ?? storedName }, set: { draft = $0 }))
              .multilineTextAlignment(.trailing)
              .textContentType(.name)
              .submitLabel(.done)
              .onSubmit(save)
          }
        } else {
          LabeledContent("Name", value: user.displayName)
        }
        if let email = user.email { LabeledContent("Email", value: email) }
      } footer: {
        if let failure { Text(failure) }
      }
    }
    .formStyle(.grouped)
    .navigationTitle("Account")
    .toolbar {
      if user.organization == nil {
        ToolbarItem(placement: .confirmationAction) {
          Button("Save", action: save)
            .disabled(saving || name.isEmpty || name == storedName)
        }
      }
    }
    .disabled(saving)
  }

  private func save() {
    guard !saving, user.organization == nil, !name.isEmpty, name != storedName else { return }
    saving = true
    failure = nil
    Task {
      defer { saving = false }
      do throws(AlightAccountError) {
        try await DeviceAccount.device.client.updateName(name, forSubject: user.request.subject)
        dismiss()
      } catch {
        Logger(label: "harmony.account-details").warning("name not saved", metadata: ["error": "\(error)"])
        failure = Self.saveFailure(error)
      }
    }
  }

  private static func saveFailure(_ error: AlightAccountError) -> String {
    switch error {
    case .invalidInput: "Couldn’t save your name. Use between 1 and 256 characters."
    case .signedOut: "Couldn’t save your name because you’re signed out. Sign in, then try again."
    case .rateLimited: "Couldn’t save your name after too many tries. Wait a few minutes, then try again."
    case .unavailable(.network): "Couldn’t save your name because Alight Account can’t be reached. Check your connection, then try again."
    case .cancelled: "Couldn’t save your name because the account changed. Check which account is selected, then try again."
    case .keychain, .unavailable(.savedSignIns), .unavailable(.workSelectionUnsupported):
      "Couldn’t save your name because this device’s saved sign-in can’t be read. Unlock the device, then try again."
    case .unavailable(.service), .unavailable(.notHTTP), .unavailable(.interrupted), .sessionFailed, .unexpectedResponse:
      "Couldn’t save your name because Alight Account has a problem. Try again in a few minutes."
    case .rejected, .unconfirmed, .alreadyRegistered, .invalidCode, .expiredCode, .weakPassword, .passkeyUnavailable:
      "Couldn’t save your name because Alight Account refused the change. Sign out, sign in again, then try once more."
    }
  }
}

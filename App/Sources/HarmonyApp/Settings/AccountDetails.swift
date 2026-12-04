import AlightAccount
import AlightUIOutsiderUI
import SwiftUI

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
      do {
        try await DeviceAccount.device.client.updateName(name, forSubject: user.request.subject)
        dismiss()
      } catch {
        failure = "Couldn’t save your name. Try again."
      }
    }
  }
}

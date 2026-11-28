import HarmonyUI
import SwiftUI

/// Every settings screen: a native grouped `Form`, so rows, separators,
/// backgrounds and Dynamic Type are the system's own.
struct SettingsPage<Content: View>: View {
  @ViewBuilder let content: Content

  var body: some View {
    // The system's grouped colors, resolved for a sheet at the base level.
    Form { content }
      .formStyle(.grouped)
      .sheetPage()
  }
}

/// A group of settings rows: a `Section` with an optional header and footer.
struct SettingsCard<Content: View>: View {
  var title: String?
  var footer: String?
  @ViewBuilder let content: Content

  var body: some View {
    Section {
      content
    } header: {
      if let title { Text(title) }
    } footer: {
      if let footer { Text(footer) }
    }
  }
}

/// A row's icon, title and optional subtitle, as a system `Label`.
struct SettingsLabel: View {
  let systemImage: String
  let title: String
  var subtitle: String?

  var body: some View {
    Label {
      Text(title)
      if let subtitle { Text(subtitle) }
    } icon: {
      Image(systemName: systemImage)
        .foregroundStyle(.primary)
    }
  }
}

/// One settings row: icon, title and subtitle, and a trailing value or control.
struct SettingsRow<Trailing: View>: View {
  let systemImage: String
  let title: String
  var subtitle: String?
  @ViewBuilder let trailing: Trailing

  var body: some View {
    LabeledContent {
      trailing
    } label: {
      SettingsLabel(systemImage: systemImage, title: title, subtitle: subtitle)
    }
  }
}

/// A row that pushes `destination`, with the system's disclosure chevron.
struct SettingsNavRow<Destination: View>: View {
  let systemImage: String
  let title: String
  var subtitle: String?
  var value: String?
  @ViewBuilder let destination: Destination

  var body: some View {
    NavigationLink {
      destination
    } label: {
      SettingsRow(systemImage: systemImage, title: title, subtitle: subtitle) {
        if let value { Text(value) }
      }
    }
  }
}

/// A row with a trailing system `Toggle`.
struct SettingsToggleRow: View {
  let systemImage: String
  let title: String
  var subtitle: String?
  @Binding var isOn: Bool

  var body: some View {
    Toggle(isOn: $isOn) {
      SettingsLabel(systemImage: systemImage, title: title, subtitle: subtitle)
    }
  }
}

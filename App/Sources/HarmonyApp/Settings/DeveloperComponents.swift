import AlightUI
import HarmonyUI
import SwiftUI

#if os(iOS)
  import UIKit
#elseif os(macOS)
  import AppKit
#endif

/// A group of developer rows: text only, no icons.
struct DevSection<Content: View>: View {
  var title: String?
  var footer: String?
  @ViewBuilder let content: Content

  var body: some View {
    AlightSettingsSection(title, footer: footer) { content }
  }
}

/// A title with an optional detail line under it and a trailing value or control.
struct DevRow<Trailing: View>: View {
  let title: String
  var detail: String?
  @ViewBuilder let trailing: Trailing

  var body: some View {
    LabeledContent {
      trailing
    } label: {
      Text(title)
      if let detail {
        Text(detail)
          .lineLimit(2)
          .truncationMode(.middle)
      }
    }
  }
}

extension DevRow where Trailing == EmptyView {
  init(title: String, detail: String? = nil) {
    self.init(title: title, detail: detail) { EmptyView() }
  }
}

/// A value shown next to its title.
struct DevValueRow: View {
  let title: String
  let value: String

  var body: some View {
    LabeledContent(title, value: value)
  }
}

/// A title over a value; tapping copies `copyText`, or the value.
struct DevCopyRow: View {
  let title: String
  let value: String
  var copyText: String?
  @Environment(\.showBanner) private var showBanner

  var body: some View {
    Button {
      copy(copyText ?? value)
      showBanner("\(title) copied")
    } label: {
      DevRow(title: title, detail: value)
    }
    .foregroundStyle(.primary)
  }

  private func copy(_ text: String) {
    #if os(iOS)
      UIPasteboard.general.string = text
    #elseif os(macOS)
      NSPasteboard.general.clearContents()
      NSPasteboard.general.setString(text, forType: .string)
    #endif
  }
}

/// A row that pushes `destination`.
struct DevNavRow<Destination: View>: View {
  let title: String
  var detail: String?
  var value: String?
  @ViewBuilder let destination: Destination

  var body: some View {
    NavigationLink {
      destination
    } label: {
      DevRow(title: title, detail: detail) {
        if let value { Text(value) }
      }
    }
  }
}

/// An action row.
struct DevButtonRow: View {
  let title: String
  var role: ButtonRole?
  let action: () -> Void

  var body: some View {
    Button(title, role: role, action: action)
  }
}

/// A row with a trailing toggle.
struct DevToggleRow: View {
  let title: String
  var detail: String?
  @Binding var isOn: Bool

  var body: some View {
    Toggle(isOn: $isOn) {
      Text(title)
      if let detail { Text(detail) }
    }
  }
}

/// A label with its icon after the title.
struct TrailingIconLabelStyle: LabelStyle {
  func makeBody(configuration: Configuration) -> some View {
    HStack(spacing: 4) {
      configuration.title
      configuration.icon.imageScale(.small)
    }
  }
}

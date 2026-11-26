import SwiftUI

/// A plugin's information table: gray labels on the left, values from the
/// middle of the row, hairlines between rows. Linked values are blue.
struct PluginFactTable: View {
  let facts: [PluginFact]
  @Environment(\.openURL) private var openURL

  var body: some View {
    VStack(spacing: 0) {
      ForEach(Array(facts.enumerated()), id: \.element.id) { index, fact in
        if index > 0 { Divider().overlay(AppsStyle.hairline) }
        GeometryReader { geometry in
          HStack(spacing: 0) {
            Text(fact.label)
              .foregroundStyle(.secondary)
              .frame(width: geometry.size.width * 0.43, alignment: .leading)
            value(fact)
              .frame(maxWidth: .infinity, alignment: .leading)
          }
          .frame(maxHeight: .infinity)
        }
        .font(AppsStyle.body)
        .lineLimit(1)
        .frame(height: 52)
      }
    }
  }

  @ViewBuilder
  private func value(_ fact: PluginFact) -> some View {
    if let link = fact.link {
      Button(fact.value) { openURL(link) }
        .buttonStyle(.plain)
        .foregroundStyle(AppsStyle.link)
    } else {
      Text(fact.value).foregroundStyle(.primary)
    }
  }
}

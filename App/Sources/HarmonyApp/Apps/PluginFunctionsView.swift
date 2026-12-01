import HarmonyCore
import SwiftUI

/// The functions of an App's HSR plugin, read ones then write ones, each
/// opening its header and description. An App with groups lists its groups
/// first, each with its count and opening its own page, then its ungrouped
/// functions: a group's functions are never all loaded at once.
struct PluginFunctionsView: View {
  let plugin: Plugin
  let open: (AppsDestination) -> Void

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 0) {
        if !plugin.groups.isEmpty { groups }
        group("Read actions", plugin.functions.filter { $0.access != "write" })
        group("Write actions", plugin.functions.filter { $0.access == "write" })
      }
      .padding(.horizontal, 20)
      .padding(.bottom, 32)
    }
    .scrollIndicators(.hidden)
    .background(AppsStyle.page.ignoresSafeArea())
    .navigationTitle("Functions")
    #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
    #endif
  }

  private var groups: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text("Groups")
        .font(AppsStyle.sectionTitle)
        .padding(.top, 30)
        .padding(.bottom, 14)
        .accessibilityAddTraits(.isHeader)
      LazyVStack(spacing: 0) {
        ForEach(Array(plugin.groups.enumerated()), id: \.element.id) { index, group in
          if index > 0 { Rectangle().fill(AppsStyle.hairline).frame(height: 1) }
          HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
              Text(group.name.split(separator: ".").last.map(String.init) ?? group.name)
                .font(AppsStyle.body).foregroundStyle(.primary)
              Text(group.summary).font(AppsStyle.rowDetail).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            if let count = group.functionCount {
              Text("\(count)").font(AppsStyle.body).foregroundStyle(.secondary)
            }
            Image(systemName: "chevron.right")
              .font(.system(size: 15, weight: .semibold))
              .foregroundStyle(.tertiary)
          }
          .frame(minHeight: AppsStyle.cardRowHeight + 6)
          .appsTapTarget(group.name) { open(.pluginGroup(plugin.id, group: group.name)) }
        }
      }
      .padding(.horizontal, 20)
      .background(AppsStyle.card, in: RoundedRectangle(cornerRadius: AppsStyle.cardRadius, style: .continuous))
    }
  }

  @ViewBuilder
  private func group(_ title: String, _ functions: [AppDetails.Function]) -> some View {
    if !functions.isEmpty {
      Text(title)
        .font(AppsStyle.sectionTitle)
        .padding(.top, 30)
        .padding(.bottom, 14)
        .accessibilityAddTraits(.isHeader)
      VStack(spacing: 0) {
        ForEach(Array(functions.enumerated()), id: \.element.id) { index, function in
          if index > 0 { Rectangle().fill(AppsStyle.hairline).frame(height: 1) }
          HStack(spacing: 16) {
            Text(function.name).font(AppsStyle.body).foregroundStyle(.primary)
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
              .font(.system(size: 15, weight: .semibold))
              .foregroundStyle(.tertiary)
          }
          .frame(minHeight: AppsStyle.cardRowHeight + 6)
          .appsTapTarget(function.name) { open(.pluginFunction(plugin.id, name: function.name)) }
        }
      }
      .padding(.horizontal, 20)
      .background(AppsStyle.card, in: RoundedRectangle(cornerRadius: AppsStyle.cardRadius, style: .continuous))
    }
  }
}

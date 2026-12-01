import HarmonyCore
import SwiftUI

/// The functions of an App's HSR plugin, read ones then write ones, each
/// opening its header and description.
struct PluginFunctionsView: View {
  let plugin: Plugin
  let open: (AppsDestination) -> Void

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 0) {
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

import HarmonyCore
import SwiftUI

/// One function of an App's HSR plugin: its Swift header, whether it reads or
/// writes, and what it does.
struct PluginFunctionView: View {
  let function: AppDetails.Function

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 18) {
        Text(function.header)
          .font(.system(.body, design: .monospaced))
          .textSelection(.enabled)
          .padding(18)
          .frame(maxWidth: .infinity, alignment: .leading)
          .background(AppsStyle.card, in: RoundedRectangle(cornerRadius: AppsStyle.cardRadius, style: .continuous))
        Text(function.access == "write" ? "Changes data" : "Only reads")
          .font(AppsStyle.rowDetail)
          .foregroundStyle(.secondary)
        Text(function.description)
          .font(AppsStyle.body)
      }
      .padding(20)
    }
    .scrollIndicators(.hidden)
    .background(AppsStyle.page.ignoresSafeArea())
    .navigationTitle(function.name)
    #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
    #endif
  }
}

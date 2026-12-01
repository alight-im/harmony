import HarmonyCore
import HarmonyUI
import SwiftUI

/// Picks whether a temporary chat's replies read memory.
struct TemporaryChatSettingsSheet: View {
  @Environment(AppModel.self) private var app
  @Environment(\.dismiss) private var dismiss
  /// The content's height, which the sheet takes as its only detent.
  @State private var height: CGFloat = 360
  /// The title's space above and below, so it sits evenly between the
  /// sheet's top edge and the first option.
  private let titleMargin: CGFloat = 24

  var body: some View {
    VStack(spacing: 14) {
      Text("Temporary chat settings")
        .font(.title3.weight(.semibold))
        .padding(.bottom, titleMargin - 14)
      option(
        .personalized, title: "Personalized",
        detail: "This chat can read your memory, but never changes it.")
      option(
        .unpersonalized, title: "Unpersonalized",
        detail: "This chat ignores your memory entirely.")
      // The system's prominent glass button at its standard large size, with
      // no height of our own, tinted with the primary color: white in dark
      // mode, black in light.
      Button { dismiss() } label: {
        Text("Done")
          .fontWeight(.semibold)
          .foregroundStyle(Color.harmonyPrimaryButtonForeground)
          .frame(maxWidth: .infinity)
      }
      .buttonStyle(.glassProminent)
      .controlSize(.large)
      .tint(.primary)
      .padding(.top, 6)
    }
    // No bottom padding: the sheet's own bottom safe area is the standard
    // margin under the last control.
    .padding(.horizontal, 24)
    .padding(.top, titleMargin)
    .fixedSize(horizontal: false, vertical: true)
    .onGeometryChange(for: CGFloat.self, of: \.size.height) { height = $0 }
    .presentationDetents([.height(height)])
  }

  private func option(_ choice: TemporaryChat, title: String, detail: String) -> some View {
    let chosen = (app.newTemporary ?? .personalized) == choice
    return Button { app.newTemporary = choice } label: {
      HStack(alignment: .top) {
        VStack(alignment: .leading, spacing: 4) {
          Text(title).font(.body)
          Text(detail).font(.subheadline).foregroundStyle(.secondary)
        }
        Spacer()
        if chosen { Image(systemName: "checkmark.circle.fill").font(.title3) }
      }
      .padding(16)
      .frame(maxWidth: .infinity, alignment: .leading)
      // Content, not a control, so no glass: an outline marks the choice.
      .contentShape(RoundedRectangle(cornerRadius: 22))
      .overlay {
        RoundedRectangle(cornerRadius: 22)
          .strokeBorder(chosen ? Color.primary : Color.secondary.opacity(0.25), lineWidth: chosen ? 2 : 1)
      }
    }
    .buttonStyle(.plain)
  }
}

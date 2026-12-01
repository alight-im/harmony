import HarmonyUI
import SwiftUI

/// A web tool's sources, each its site's icon, title and site, opening the
/// page on tap.
struct WebSourceList: View {
  var sources: [WebSource]
  @Environment(\.openURL) private var openURL

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      ForEach(sources) { source in
        Button { openURL(source.url) } label: { row(source) }
          .buttonStyle(.plain)
      }
    }
    .padding(.vertical, 8)
  }

  private func row(_ source: WebSource) -> some View {
    HStack(alignment: .top, spacing: 14) {
      AsyncImage(url: source.iconURL) { image in
        image.resizable().scaledToFit()
      } placeholder: {
        Image(systemName: "globe").foregroundStyle(.secondary)
      }
      .frame(width: 18, height: 18)
      .padding(4)
      .background(Color.harmonyPageBackground, in: Circle())
      .padding(.top, 1)
      VStack(alignment: .leading, spacing: 3) {
        Text(source.title)
          .font(.body)
          .foregroundStyle(.primary)
          .lineLimit(1)
        Text(source.site)
          .font(.subheadline)
          .foregroundStyle(.secondary)
          .lineLimit(1)
      }
      Spacer(minLength: 0)
    }
    .padding(.horizontal, 18)
    .padding(.vertical, 12)
    .contentShape(Rectangle())
  }
}

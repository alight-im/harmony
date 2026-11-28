import Foundation
import HarmonyCore
import SwiftUI

/// Home's recents: the pages opened last on this device as a row of cards
/// (PAPER.md, Home).
struct PaperRecentsStrip: View {
  let pages: [PageRecord]
  let onOpen: (PageRecord) -> Void

  var body: some View {
    ScrollView(.horizontal) {
      HStack(spacing: 10) {
        ForEach(pages) { page in
          Button {
            onOpen(page)
          } label: {
            VStack(alignment: .leading, spacing: 6) {
              PaperPageIcon(icon: page.icon, size: 22)
              Text(page.title)
                .font(.subheadline.weight(.semibold))
                .lineLimit(2)
                .multilineTextAlignment(.leading)
              Spacer(minLength: 0)
              Text("Edited \(Date(timeIntervalSince1970: Double(page.updated) / 1_000), format: .relative(presentation: .named))")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
            .padding(12)
            .frame(width: 150, height: 116, alignment: .topLeading)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
          }
          .buttonStyle(.plain)
        }
      }
      .padding(.horizontal, 16)
    }
    .scrollIndicators(.hidden)
  }
}

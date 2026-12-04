import AlightUIOutsiderUI
import SwiftUI

/// One component of an App on its page, side by side with the others: an
/// icon tile, its name and what tapping it does.
struct PluginComponentTile: View {
  let title: String
  let detail: String
  let systemImage: String
  let action: () -> Void

  var body: some View {
    HStack(spacing: 14) {
        Image(systemName: systemImage)
          .font(.system(size: 22, weight: .regular))
          .foregroundStyle(.secondary)
          .frame(width: AppsStyle.rowIcon, height: AppsStyle.rowIcon)
          .alightSurface(.tinted(AppsStyle.tile), in: RoundedRectangle(cornerRadius: AppsStyle.rowIcon * 0.225, style: .continuous))
        VStack(alignment: .leading, spacing: 3) {
          Text(title)
            .font(AppsStyle.rowTitle)
            .foregroundStyle(.primary)
          Text(detail)
            .font(AppsStyle.rowDetail)
            .foregroundStyle(.secondary)
        }
        .lineLimit(1)
        Spacer(minLength: 0)
    }
    .appsTapTarget(title, action: action)
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

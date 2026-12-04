import AlightUIOutsiderUI
import SwiftUI

/// Composer actions with the same icon size and label weight as the sidebar.
struct AddMenuCard: View {
  let items: [AddMenuItem]
  let select: (AddMenuItem) -> Void

  static let cornerRadius: CGFloat = 38
  static let width: CGFloat = 282
  static let disc = AlightMetrics.floatingButtonSize
  static let rowHeight: CGFloat = 66

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      ForEach(items) { item in
        Button {
          select(item)
        } label: {
          HStack(spacing: 16) {
            Image(systemName: item.icon)
              .font(.title3.weight(.medium))
              .frame(width: Self.disc, height: Self.disc)
              .alightSurface(.tinted(Color.primary.opacity(0.06)), in: Circle())
            Text(item.title).font(.title2.weight(.medium))
            Spacer(minLength: 0)
          }
          .frame(minHeight: Self.rowHeight)
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.primary)
      }
    }
    .padding(.horizontal, 24)
    .padding(.vertical, 12)
    .frame(width: AddMenuCard.width)
  }
}

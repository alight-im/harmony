import AlightUI
import SwiftUI

/// The add menu card, measured off ChatGPT's (a 428-point iPhone at 3 px a
/// point): 282 points wide, 66.7-point rows, 42.3-point icon discs inset
/// 24.3 points, 17.3 points from disc to title, 22-point titles, and 12.3
/// points above the first row and below the last.
struct AddMenuCard: View {
  let items: [AddMenuItem]
  let select: (AddMenuItem) -> Void

  static let glass = Glass.regular
  static let cornerRadius: CGFloat = 38
  static let width: CGFloat = 282
  static let disc: CGFloat = 42.33
  static let rowHeight: CGFloat = 66.67

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      ForEach(items) { item in
        Button {
          select(item)
        } label: {
          HStack(spacing: 17.33) {
            Image(systemName: item.icon)
              .font(.system(size: 18, weight: .regular))
              .frame(width: Self.disc, height: Self.disc)
              .alightSurface(.tinted(Color.primary.opacity(0.06)), in: Circle())
            Text(item.title).font(.system(size: 22))
            Spacer(minLength: 0)
          }
          .frame(height: Self.rowHeight)
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.primary)
      }
    }
    .padding(.horizontal, 24.33)
    .padding(.vertical, 12.33)
    .frame(width: AddMenuCard.width)
  }
}

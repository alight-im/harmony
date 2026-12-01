import SwiftUI

/// The add menu card, sized after ChatGPT's: 72pt rows, 45pt icon discs and
/// the same 25pt inset from every edge of the card to the first disc.
struct AddMenuCard: View {
  let items: [AddMenuItem]
  let select: (AddMenuItem) -> Void

  static let glass = Glass.regular
  static let cornerRadius: CGFloat = 40
  static let width: CGFloat = 300

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      ForEach(items) { item in
        Button {
          select(item)
        } label: {
          HStack(spacing: 18) {
            Image(systemName: item.icon)
              .font(.system(size: 18, weight: .regular))
              .frame(width: 45, height: 45)
              .background(Color.primary.opacity(0.06), in: Circle())
            Text(item.title).font(.system(size: 20))
            Spacer(minLength: 0)
          }
          .padding(.vertical, 13.5)
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.primary)
      }
    }
    .padding(.horizontal, 25)
    .padding(.vertical, 11.5)
    .frame(width: AddMenuCard.width)
  }
}

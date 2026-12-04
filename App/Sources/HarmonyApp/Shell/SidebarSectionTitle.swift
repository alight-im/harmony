import SwiftUI

/// A caption above a group of sidebar rows, such as Pinned: small and gray,
/// or with `prominent` a full-size title, as the phone's full-window sidebar
/// shows. With `isExpanded`, a chevron that folds the group away or opens it.
struct SidebarSectionTitle: View {
  var title: String
  /// The group's open state, for a group that folds; nil for one that
  /// does not.
  var isExpanded: Binding<Bool>?
  /// Whether the title is full size, with more room above it.
  var prominent = false

  var body: some View {
    HStack {
      Text(title)
        .font(prominent ? .body.weight(.medium) : .subheadline)
        .foregroundStyle(prominent ? .primary : .secondary)
      Spacer()
      if let isExpanded {
        Image(systemName: "chevron.up")
          .font(.caption.weight(.semibold))
          .foregroundStyle(.secondary)
          .rotationEffect(.degrees(isExpanded.wrappedValue ? 0 : 180))
      }
    }
    .padding(.horizontal, prominent ? 10 : 8)
    .padding(.top, prominent ? 26 : 14)
    .padding(.bottom, 2)
    .frame(minHeight: Constants.minimumTapTarget)
    .contentShape(Rectangle())
    .onTapGesture {
      guard let isExpanded else { return }
      withAnimation(.snappy(duration: 0.25)) { isExpanded.wrappedValue.toggle() }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(title)
    .accessibilityValue(isExpanded.map { $0.wrappedValue ? "Expanded" : "Collapsed" } ?? "")
    .accessibilityAddTraits(isExpanded == nil ? .isHeader : [.isHeader, .isButton])
  }
}

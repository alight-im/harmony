import AlightUIOutsiderUI
import SwiftUI

/// A small gray caption above a group of sidebar rows, such as Pinned; with
/// `isExpanded`, a chevron that folds the group away or opens it.
struct SidebarSectionTitle: View {
  var title: String
  /// The group's open state, for a group that folds; nil for one that
  /// does not.
  var isExpanded: Binding<Bool>?

  var body: some View {
    HStack {
      Text(title)
        .font(Platform.isTouchDevice ? .body.weight(.medium) : .subheadline)
        .foregroundStyle(Platform.isTouchDevice ? Color.primary : Color.secondary)
      Spacer()
      if let isExpanded {
        Image(systemName: "chevron.up")
          .font(.caption.weight(.semibold))
          .foregroundStyle(.secondary)
          .rotationEffect(.degrees(isExpanded.wrappedValue ? 0 : 180))
      }
    }
    .padding(.horizontal, Platform.isTouchDevice ? 10 : 8)
    .padding(.top, Platform.isTouchDevice ? 36 : 14)
    .padding(.bottom, Platform.isTouchDevice ? 12 : 2)
    .frame(minHeight: AlightMetrics.minimumTapTarget)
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

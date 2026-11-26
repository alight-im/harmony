import SwiftUI

/// A small gray caption above a group of sidebar rows, such as PINNED.
struct SidebarSectionTitle: View {
  var title: String

  var body: some View {
    Text(title)
      .font(.caption.weight(.semibold))
      .foregroundStyle(.secondary)
      .padding(.horizontal, 4)
      .padding(.top, 12)
      .padding(.bottom, 4)
  }
}

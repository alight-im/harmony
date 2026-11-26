import SwiftUI

/// The sidebar's search field; it filters the loaded conversations by title.
struct SidebarSearchView: View {
  @Binding var searchText: String

  var body: some View {
    Label {
      TextField("Search", text: $searchText)
        .textFieldStyle(.plain)
        .autocorrectionDisabled()
    } icon: {
      Image(systemName: "magnifyingglass")
        .foregroundStyle(.secondary)
    }
    .padding(.horizontal, 12)
    .frame(minHeight: Constants.minimumTapTarget)
    .glassEffect(.clear.interactive(), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
  }
}

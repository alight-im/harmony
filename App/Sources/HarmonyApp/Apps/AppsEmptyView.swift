import SwiftUI

/// What the Apps page shows when there is nothing to list.
struct AppsEmptyView: View {
  let title: String
  let systemImage: String

  var body: some View {
    EmptyPageSymbol(label: title, systemImage: systemImage)
      .frame(maxWidth: .infinity)
      .padding(.top, 120)
  }
}

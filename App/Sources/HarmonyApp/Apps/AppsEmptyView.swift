import SwiftUI

/// What the Apps page shows when there is nothing to list.
struct AppsEmptyView: View {
  let title: String
  let message: String
  let systemImage: String

  var body: some View {
    ContentUnavailableView(title, systemImage: systemImage, description: Text(message))
      .frame(maxWidth: .infinity)
      .padding(.top, 120)
  }
}

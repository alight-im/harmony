import SwiftUI

/// A round avatar showing a person's initials.
struct AvatarView: View {
  var name: String
  var url: URL?

  var body: some View {
    ZStack {
      Circle().fill(Color.accentColor.opacity(0.18))
      Text(initials)
        .font(.caption.bold())
        .foregroundStyle(Color.accentColor)
    }
    .frame(width: 36, height: 36)
    .accessibilityHidden(true)
  }

  private var initials: String {
    name.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined()
  }
}

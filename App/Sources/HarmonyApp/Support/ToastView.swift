import AlightUI
import SwiftUI

struct ToastView: View {
  var message: String

  var body: some View {
    Text(message)
      .font(.callout.weight(.medium))
      .padding(.horizontal, 14)
      .padding(.vertical, 10)
      .alightSurface(.material(.regular), in: Capsule())
      .shadow(radius: 12)
  }
}

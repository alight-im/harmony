import SwiftUI

struct GlassPanel<Content: View>: View {
  @ViewBuilder var content: Content

  var body: some View {
    content
      .padding(14)
      .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
  }
}

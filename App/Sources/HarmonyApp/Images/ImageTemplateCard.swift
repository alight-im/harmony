import SwiftUI

/// A template's tile on the Images page: its gradient, symbol and title.
struct ImageTemplateCard: View {
  let template: ImageTemplate

  var body: some View {
    ZStack(alignment: .bottomLeading) {
      LinearGradient(colors: template.colors, startPoint: .top, endPoint: .bottom)
      Image(systemName: template.symbol)
        .font(.system(size: 60, weight: .light))
        .foregroundStyle(.white.opacity(0.9))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
      LinearGradient(colors: [.clear, .black.opacity(0.22)], startPoint: .center, endPoint: .bottom)
      Text(template.title)
        .font(.system(size: 16, weight: .semibold))
        .foregroundStyle(.white)
        .padding(14)
    }
    .aspectRatio(0.8, contentMode: .fit)
    .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
  }
}

import SwiftUI

/// A model family's mark: its official logo in a rounded square, or the
/// family's initial when it has no logo.
///
/// The catalog carries `iconLight` and `iconDark` strings, but the data spec
/// does not say what they hold or how an app fetches them, so they are not
/// interpreted; the logo comes from the family's name.
struct ModelIcon: View {
  let label: String
  var size: CGFloat = 32

  var body: some View {
    ZStack {
      RoundedRectangle(cornerRadius: size / 4)
        .fill(Color.secondary.opacity(0.12))
      if let logo = BrandLogo.name(forFamily: label) {
        BrandLogo(name: logo, size: size * 0.62)
      } else {
        Text(String(label.first ?? "?"))
          .font(.system(size: size * 0.47, weight: .semibold))
          .foregroundStyle(.secondary)
      }
    }
    .frame(width: size, height: size)
    .accessibilityHidden(true)
  }
}

import SwiftUI
#if canImport(UIKit)
  import UIKit
#else
  import AppKit
#endif

/// A plugin or skill icon on its rounded tile, with the hairline the reference
/// draws around dark tiles.
struct PluginIconView: View {
  let icon: PluginIcon
  let size: CGFloat

  /// The tile's corner radius: about a fifth of its side, as iOS draws app icons.
  private var radius: CGFloat { size * 0.225 }

  var body: some View {
    tile
      .frame(width: size, height: size)
      .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
      .overlay {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
          .strokeBorder(AppsStyle.hairline, lineWidth: 1)
      }
      .accessibilityHidden(true)
  }

  @ViewBuilder
  private var tile: some View {
    switch icon {
    case .image(let url):
      AsyncImage(url: url) { image in
        image.resizable().scaledToFill()
      } placeholder: {
        AppsStyle.tile
      }
    case .picture(let data):
      #if canImport(UIKit)
        if let image = UIImage(data: data) {
          Image(uiImage: image).resizable().scaledToFill()
        } else {
          AppsStyle.tile
        }
      #else
        if let image = NSImage(data: data) {
          Image(nsImage: image).resizable().scaledToFill()
        } else {
          AppsStyle.tile
        }
      #endif
    case .symbol(let name, let foreground, let background):
      ZStack {
        background.color
        Image(systemName: name)
          .font(.system(size: size * 0.42, weight: .semibold))
          .foregroundStyle(foreground.color)
      }
    }
  }
}

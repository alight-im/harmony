import SwiftUI

#if os(macOS)
  import AppKit
#endif

#if os(iOS)
  typealias PlatformColor = UIColor
  extension Color {
    static func adaptive(light: PlatformColor, dark: PlatformColor) -> Color {
      Color(uiColor: PlatformColor { $0.userInterfaceStyle == .dark ? dark : light })
    }
  }
#else
  typealias PlatformColor = NSColor
  extension Color {
    static func adaptive(light: PlatformColor, dark: PlatformColor) -> Color {
      Color(
        nsColor: NSColor(name: nil) { appearance in
          appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        })
    }
  }
#endif

extension PlatformColor {
  /// An opaque sRGB color from a hex value such as `0xF4F4F4`.
  static func rgb(_ hex: UInt32) -> PlatformColor {
    PlatformColor(
      red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
      blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
  }
}

/// The app's backgrounds, fields and bubbles come from the ``ColorPalette``
/// picked in Developer › UI. Both keep white pages in light and pure black
/// (AMOLED) pages in dark; text and labels stay the system's own colors.
#if os(iOS)
  extension Color {
    /// A token that resolves from the current ``ColorPalette`` each time it is drawn.
    private static func palette(harmony: PlatformColor, foreign: PlatformColor) -> Color {
      Color(
        uiColor: PlatformColor { traits in
          (ColorPalette.current == .foreign ? foreign : harmony).resolvedColor(with: traits)
        })
    }

    private static func dark(_ light: PlatformColor, _ dark: PlatformColor) -> PlatformColor {
      PlatformColor { $0.userInterfaceStyle == .dark ? dark : light }
    }

    /// A plain screen: a conversation, a page. Pure black in dark.
    static var harmonySystemBackground: Color { harmonyPageBackground }
    static var harmonyPageBackground: Color {
      palette(harmony: .systemBackground, foreign: dark(.rgb(0xFCFCFC), .black))
    }
    /// A screen of grouped cards.
    static var harmonyCardPage: Color { Color(uiColor: .systemGroupedBackground) }
    /// A card on a grouped screen.
    static var harmonyCard: Color {
      palette(harmony: .secondarySystemGroupedBackground, foreign: dark(.secondarySystemGroupedBackground, .rgb(0x252528)))
    }
    /// The sidebar behind the page; pure black in dark.
    static var harmonySidebarBackground: Color {
      palette(harmony: dark(.secondarySystemBackground, .black), foreign: dark(.rgb(0xFCFCFC), .black))
    }
    /// Fields and boxes on a plain screen.
    static var harmonySurface: Color {
      palette(harmony: .secondarySystemBackground, foreign: dark(.rgb(0xF4F4F4), .rgb(0x2C2C2C)))
    }
    /// The person's own message bubble.
    static var harmonyBubble: Color {
      palette(harmony: .secondarySystemBackground, foreign: dark(.rgb(0xF4F4F4), .rgb(0x525252)))
    }
    static var harmonySurfaceForeground: Color { Color(uiColor: .label) }
    static var harmonyPrimaryButtonBackground: Color { Color(uiColor: .label) }
    static var harmonyPrimaryButtonForeground: Color { harmonyPageBackground }
  }
#else
  extension Color {
    static var harmonySystemBackground: Color { Color(nsColor: .windowBackgroundColor) }
    static var harmonyPageBackground: Color { Color(nsColor: .windowBackgroundColor) }
    static var harmonyCardPage: Color { Color(nsColor: .windowBackgroundColor) }
    static var harmonyCard: Color { Color(nsColor: .controlBackgroundColor) }
    static var harmonySidebarBackground: Color { Color(nsColor: .underPageBackgroundColor) }
    static var harmonySurface: Color { Color(nsColor: .controlBackgroundColor) }
    static var harmonyBubble: Color { Color(nsColor: .controlBackgroundColor) }
    static var harmonySurfaceForeground: Color { Color(nsColor: .labelColor) }
    static var harmonyPrimaryButtonBackground: Color { Color(nsColor: .labelColor) }
    static var harmonyPrimaryButtonForeground: Color { Color(nsColor: .windowBackgroundColor) }
  }
#endif

extension Color {
  /// Brand accent — matches apps/web's `--accent` token (light: rust, dark: warm orange).
  static var harmonyAccent: Color {
    adaptive(
      light: PlatformColor(displayP3Red: 0.741, green: 0.365, blue: 0.227, alpha: 1),
      dark: PlatformColor(displayP3Red: 0.851, green: 0.467, blue: 0.341, alpha: 1)
    )
  }

  static var harmonyAccentSoft: Color {
    adaptive(
      light: PlatformColor(displayP3Red: 0.741, green: 0.365, blue: 0.227, alpha: 0.1),
      dark: PlatformColor(displayP3Red: 0.851, green: 0.467, blue: 0.341, alpha: 0.14)
    )
  }

  static var harmonyCodeBlockBackground: Color {
    adaptive(
      light: PlatformColor(displayP3Red: 0.11, green: 0.11, blue: 0.13, alpha: 1),
      dark: PlatformColor(displayP3Red: 0.18, green: 0.18, blue: 0.20, alpha: 1)
    )
  }
}

struct CardBackgroundModifier: ViewModifier {
  func body(content: Content) -> some View {
    content
      .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
      .overlay {
        RoundedRectangle(cornerRadius: 8, style: .continuous)
          .stroke(.quaternary, lineWidth: 1)
      }
  }
}

extension View {
  func cardBackground() -> some View {
    modifier(CardBackgroundModifier())
  }

  func hiddenWhen(_ hidden: Bool) -> some View {
    opacity(hidden ? 0 : 1)
      .accessibilityHidden(hidden)
  }
}

extension View {
  /// Makes a list row tappable as a button, so a touch that starts a scroll is
  /// cancelled instead of opening the row the way `onTapGesture` would.
  /// Caps the width at `Constants.readableWidth` and centers it.
  func readableColumn() -> some View {
    frame(maxWidth: Constants.readableWidth)
      .frame(maxWidth: .infinity)
  }

  /// Makes the whole row run `action` on a tap. A tap, not a `Button`: a
  /// button inside a scroll view still fires when the finger slides sideways
  /// across a full-width row (a swipe to open the sidebar, say), while a tap
  /// gives up as soon as the finger moves.
  func rowAction(_ action: @escaping () -> Void) -> some View {
    contentShape(Rectangle())
      .onTapGesture(perform: action)
      .accessibilityElement(children: .combine)
      .accessibilityAddTraits(.isButton)
      .accessibilityAction { action() }
  }
}

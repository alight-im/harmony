import AlightUI
import HarmonyUI
import SwiftUI

/// The app's window, for the `@main` app of the `Harmony` executable.
public struct HarmonyScene: Scene {
  @State private var session = SessionManager()
  @State private var settings = DeviceSettings()
  /// Where the toolbar's button row is, which the composer and the
  /// banners are placed against.
  @State private var composerMetrics = DockedComposerMetrics()
  @State private var background = BackgroundTime()
  @Environment(\.scenePhase) private var scenePhase


  public init() {
    // Harmony paints with HarmonyUI's neutral greys only: Developer › UI no
    // longer offers a palette, so a choice stored by an older build must not
    // linger.
    UserDefaults.standard.set(ColorPalette.foreign.rawValue, forKey: ColorPalette.key)
    #if DEBUG
      _ = DebugDeviceLogs.shared
      #if os(iOS)
        NavigationBarMarginLog.install()
      #endif
    #endif
  }

  public var body: some Scene {
    // One window: every window would run the account's data layer, and only
    // one may have its replica open at a time.
    #if os(macOS)
      Window("Harmony", id: "main") { content }
        .handlesExternalEvents(matching: ["*"])
        .defaultSize(width: 1280, height: 860)
        .windowStyle(.hiddenTitleBar)
    #else
      WindowGroup { content }
    #endif
  }

  private var content: some View {
    RootView()
      .environment(session)
      .environment(settings)
      .environment(composerMetrics)
      // The app's banners, signed in or not, on the toolbar's button row as
      // the composer measures it.
      .alightBanners()
      .environment(\.alightBannerTop, .toolbarRow(composerMetrics))
      .onChange(of: scenePhase) { _, phase in background.handle(phase) }
  }
}

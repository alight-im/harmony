import ClerkKit
import HarmonyUI
import Logging
import SwiftUI

/// The app's window, for the `@main` app of the `Harmony` executable.
public struct HarmonyScene: Scene {
  @State private var session = SessionManager()
  @State private var settings = DeviceSettings()
  @State private var toasts = ToastCenter()
  @State private var background = BackgroundTime()
  @Environment(\.scenePhase) private var scenePhase

  private static let logger = Logger(label: "harmony.scene")

  public init() {
    #if DEBUG
      _ = DebugDeviceLogs.shared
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
      .environment(toasts)
      .onChange(of: scenePhase) { _, phase in background.handle(phase) }
      .onOpenURL { url in
        Task {
          do {
            _ = try await Clerk.shared.handle(url)
          } catch {
            Self.logger.error("could not handle the opened URL", metadata: ["url": "\(url)", "error": "\(error)"])
          }
        }
      }
  }
}

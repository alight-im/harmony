import Foundation
import HarmonyClient
import HarmonyCore

#if os(iOS)
  import UIKit
#endif

/// Where a feedback report was made: the device, the app and the screen.
struct FeedbackContext {
  var device: String
  var system: String
  var app: String
  var screen: String
  var conversation: String?
  /// Developers' details, debug builds only.
  var diagnostics: String?

  @MainActor
  init(app model: AppModel) {
    device = Self.deviceModel()
    #if os(iOS)
      system = "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)"
    #else
      system = "macOS \(ProcessInfo.processInfo.operatingSystemVersionString)"
    #endif
    let info = Bundle.main.infoDictionary
    let version = info?["CFBundleShortVersionString"] as? String ?? "?"
    let build = info?["CFBundleVersion"] as? String ?? "?"
    app = "\(version) (\(build))"
    let route = model.route
    screen = route.map { "\($0)" } ?? "none"
    if case .conversation(let id, _)? = route { conversation = id } else { conversation = nil }
    #if DEBUG
      diagnostics = [
        "route=\(screen)",
        "conversation=\(conversation ?? "-")",
        "connection=\(model.connectionState)",
        "conversations=\(model.list.conversations.count)",
        "listSynced=\(model.list.isSynced)",
        "app=\(app)",
        "device=\(device)",
        "system=\(system)",
        "time=\(Date().formatted(.iso8601))",
      ].joined(separator: "\n")
    #else
      diagnostics = nil
    #endif
  }

  /// The hardware model, such as `iPhone18,1`.
  private static func deviceModel() -> String {
    var system = utsname()
    uname(&system)
    return withUnsafeBytes(of: &system.machine) { bytes in
      String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
    }
  }
}

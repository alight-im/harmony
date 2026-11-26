import HarmonyClient

#if DEBUG
  /// A debug build's log, sent to the server (`DeviceLogs`). Made the first
  /// time anything reads it, which ``HarmonyScene`` does at launch, before the
  /// first `Logger` exists.
  enum DebugDeviceLogs {
    static let shared: DeviceLogs = {
      #if os(iOS)
        DeviceLogs.bootstrap(device: "ios")
      #else
        DeviceLogs.bootstrap(device: "mac")
      #endif
    }()
  }
#endif

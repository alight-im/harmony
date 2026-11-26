import HarmonyPluginWire

/// The account's machines, for an App's UI to pick one and run its HSR
/// plugin there with ``HarmonyApp/call(_:request:on:)``
/// (PLUGIN_ARCHITECTURE.md, From an App's UI: a control plane).
///
/// Call ``watch()`` once. The host sends the machines now and on every
/// change (one coming online, going offline, added or removed).
@MainActor
public enum HarmonyMachines {
  public private(set) static var all: [PluginMachine] = []
  public private(set) static var isLoaded = false

  public static func watch() { HarmonyOutbox.post(.watchMachines) }

  static func receive(_ machines: [PluginMachine]) {
    all = machines
    isLoaded = true
  }
}

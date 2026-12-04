import HarmonyCore
import Foundation
/// A page the Plugins page pushes.
enum AppsDestination: Hashable {
  /// An App's page.
  case plugin(Plugin.ID)
  case icon(Plugin.ID, UUID)
  /// An App's HSR plugin: permissions, accounts and the Functions link.
  case pluginHSR(Plugin.ID)
  /// The functions of an App's HSR plugin.
  case pluginFunctions(Plugin.ID)
  /// One function: its header and description.
  case pluginFunction(Plugin.ID, name: String)
  /// One group of an App's functions, read a page at a time.
  case pluginGroup(Plugin.ID, group: String)
  /// One function of a group, as its page read it.
  case pluginGroupFunction(AppDetails.Function)
  /// Every installed App.
  case installedPlugins
  /// Every App on a shelf.
  case shelf(PluginShelf)
  /// Every installed skill.
  case installedSkills
  /// A Wasm app, running.
  case wasmApp(WasmApp.ID)
  /// The configured Cairn server's repository browser.
  case cairnRepositories
}

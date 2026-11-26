import Foundation

/// A skill that comes with a plugin, shown as a chip on the plugin's page.
struct PluginSkill: Identifiable, Hashable, Sendable {
  var id: String { name }
  var name: String
}

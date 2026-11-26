import Foundation

/// A skill: written instructions the assistant loads for one kind of task.
struct Skill: Identifiable, Hashable, Sendable {
  let id: String
  var name: String
  /// One line under the name, cut to fit.
  var summary: String
  var icon: PluginIcon
  var isInstalled: Bool
  /// Whether this account wrote it.
  var isOwn: Bool
}

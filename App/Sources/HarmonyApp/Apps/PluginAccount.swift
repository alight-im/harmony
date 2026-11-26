import Foundation

/// An account connected to a plugin, such as a GitHub user.
struct PluginAccount: Identifiable, Hashable, Sendable {
  var id: String { name }
  var name: String
  /// The account's picture, or nil to show its initial.
  var avatar: URL?
}

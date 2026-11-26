import Foundation

/// Builds and deploys targets, in the order given.
public struct Deployer: Sendable {
  private let available: [any DeploymentTarget]
  private let console: Console

  /// Creates a deployer over every target this tool knows.
  public init(targets: [any DeploymentTarget], console: Console) {
    self.available = targets
    self.console = console
  }

  /// The targets to act on: those named (which must all be usable), or with
  /// none named, every target that is usable here; unusable ones are skipped
  /// with a message.
  public func select(_ named: [BuildTarget]) throws -> [any DeploymentTarget] {
    var chosen: [any DeploymentTarget] = []
    let explicit = !named.isEmpty
    for target in available where !explicit || named.contains(target.target) {
      do {
        try target.checkAvailable()
        chosen.append(target)
      } catch where !explicit {
        console("\(target.target.rawValue): skipped. \(error.localizedDescription)")
      }
    }
    return chosen
  }

  /// Builds the selected targets.
  public func build(_ named: [BuildTarget]) async throws {
    for target in try select(named) { try await target.build() }
  }

  /// Builds all selected targets first, then installs each.
  public func deploy(_ named: [BuildTarget]) async throws {
    let chosen = try select(named)
    for target in chosen { try await target.build() }
    for target in chosen { try await target.install() }
  }
}

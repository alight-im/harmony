/// A thing that can be built and then put into use.
public protocol DeploymentTarget: Sendable {
  /// Which target this is.
  var target: BuildTarget { get }
  /// Throws when the target cannot be built on this machine, saying why.
  func checkAvailable() throws
  /// Builds the target without touching anything that runs.
  func build() async throws
  /// Puts the built target into use: restarts the server or installs the app.
  func install() async throws
}

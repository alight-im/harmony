/// The Alight Cloud Services command line the ACS App's HSR plugin runs, and
/// the computer's variables it signs in with: the one place their names are
/// written, so the plugin, its App and the host agree.
public enum HSRACSCommandLine {
  /// The CLI's executable.
  public static let executable = "acs"
  /// The variable naming the default control plane.
  public static let addressVariable = "ACS_ADDRESS"
  /// The variable holding the bearer token.
  public static let tokenVariable = "ACS_TOKEN"
}

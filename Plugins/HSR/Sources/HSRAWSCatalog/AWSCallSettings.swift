/// The settings of one AWS call that are not AWS's input: they travel in
/// the request beside the input's members, under keys starting `hsr.`,
/// which no AWS member has, and the AWS App's plugin takes them out before
/// it hands the input to `aws --cli-input-json` (PLUGIN_ARCHITECTURE.md,
/// Harmony's Apps, AWS). The generator and the plugin share these names.
public enum AWSCallSettings: String, CaseIterable, Sendable {
  case region, profile, confirmed, maxItems, download, upload, uploadArgument, timeoutSeconds

  /// The data type of a request for an operation without input:
  /// `AWSCallOptions`, declared in the AWS App's script API.
  public static let type = "AWSCallOptions"

  /// The key it is encoded under: `hsr.region`.
  public var key: String { "hsr.\(rawValue)" }

  /// The input types' field for it: `hsrRegion`.
  public var field: String { "hsr" + rawValue.prefix(1).uppercased() + rawValue.dropFirst() }

  /// Its Swift type, optional in every input.
  public var swiftType: String {
    switch self {
    case .confirmed: "Bool"
    case .maxItems, .timeoutSeconds: "Int"
    default: "String"
    }
  }
}

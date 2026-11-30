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

  /// The input types' field for it: `region`, `profile` and `maxItems`,
  /// which scripts set (`.region("us-east-1")`); `hsrConfirmed` and the
  /// other settings the functions set from their own parameters.
  public var field: String {
    switch self {
    case .region, .profile, .maxItems: rawValue
    default: prefixedField
    }
  }

  /// Its field with the `hsr` prefix, `hsrRegion`: what an input type
  /// whose own AWS member is already called ``field`` uses instead.
  public var prefixedField: String { "hsr" + rawValue.prefix(1).uppercased() + rawValue.dropFirst() }

  /// What it does, the field's documentation.
  public var summary: String {
    switch self {
    case .region: "The AWS region; the profile's when nil."
    case .profile: "The AWS CLI profile; the default credential chain when nil."
    case .confirmed: "Whether the person agreed to a destructive operation."
    case .maxItems: "At most this many items, over every page."
    case .download: "The Work-folder file the streamed output is written to."
    case .upload: "The Work-folder file the streamed input is read from."
    case .uploadArgument: "The CLI option that streamed input goes to."
    case .timeoutSeconds: "The longest the call may take, in seconds."
    }
  }

  /// Its Swift type, optional in every input.
  public var swiftType: String {
    switch self {
    case .confirmed: "Bool"
    case .maxItems, .timeoutSeconds: "Int"
    default: "String"
    }
  }
}

// Part of the `HSRAWS` script module: in a Work script its folder is one
// module, imported once its tools are loaded (PLUGIN_ARCHITECTURE.md,
// Tool discovery).

/// What a synchronous Lambda invocation answered.
public struct HSRAWSLambdaInvocation: Codable, Sendable, Equatable {
  /// The invoke call's HTTP status (200 for a synchronous call that ran).
  public var statusCode: Int
  /// The version that ran.
  public var executedVersion: String?
  /// `Unhandled` when the function threw; the payload then holds the error.
  public var functionError: String?
  /// The function's response payload.
  public var payload: String

  /// A LambdaInvocation from its parts.
  public init(
    statusCode: Int, executedVersion: String? = nil, functionError: String? = nil, payload:
    String
  ) {
    self.statusCode = statusCode
    self.executedVersion = executedVersion
    self.functionError = functionError
    self.payload = payload
  }
}

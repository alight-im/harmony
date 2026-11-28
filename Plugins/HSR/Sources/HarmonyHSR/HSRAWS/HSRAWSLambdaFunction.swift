// Part of the `HSRAWS` script module: in a Work script its folder is one
// module, imported once its tools are loaded (PLUGIN_ARCHITECTURE.md,
// Tool discovery).

/// A Lambda function.
public struct HSRAWSLambdaFunction: Codable, Sendable, Equatable {
  /// The function name.
  public var name: String
  /// Its ARN.
  public var arn: String
  /// Its runtime, such as `provided.al2023`.
  public var runtime: String?
  /// Its handler.
  public var handler: String?
  /// Its memory in MB.
  public var memorySize: Int?
  /// Its timeout in seconds.
  public var timeout: Int?
  /// When it last changed.
  public var lastModified: String?
  /// Its deployment package's size in bytes.
  public var codeSize: Int?

  /// A LambdaFunction from its parts.
  public init(
    name: String, arn: String, runtime: String? = nil, handler: String? = nil, memorySize: Int?
    = nil, timeout: Int? = nil, lastModified: String? = nil, codeSize: Int? = nil
  ) {
    self.name = name
    self.arn = arn
    self.runtime = runtime
    self.handler = handler
    self.memorySize = memorySize
    self.timeout = timeout
    self.lastModified = lastModified
    self.codeSize = codeSize
  }
}

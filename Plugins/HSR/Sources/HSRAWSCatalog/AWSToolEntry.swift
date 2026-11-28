/// One AWS tool of the HSR tool list (PLUGIN_ARCHITECTURE.md, Tool
/// discovery): a generated function of a service module, with the facts
/// discovery answers. The tool list stores these as Kten.
public struct AWSToolEntry: Codable, Sendable, Equatable {
  /// The tool's name as a script calls it: `EC2.stopInstances`.
  public var name: String
  /// The service's Swift type (`EC2`); its module is `HSRAWS` + this.
  public var service: String
  /// The model's name for the service (`ec2`).
  public var modelName: String
  /// The CLI command (`ec2`, `s3api`).
  public var cliService: String
  /// The AWS operation (`StopInstances`), or the waiter's name.
  public var operation: String
  /// The CLI's name for it (`stop-instances`; a waiter's `instance-running`).
  public var cliOperation: String
  /// The declaration a script calls.
  public var header: String
  /// What it does, from AWS's documentation, and how to call it.
  public var description: String
  /// Whether it needs `confirmed: true`.
  public var isDestructive: Bool

  public init(
    name: String, service: String, modelName: String, cliService: String, operation: String, cliOperation: String,
    header: String, description: String, isDestructive: Bool
  ) {
    self.name = name
    self.service = service
    self.modelName = modelName
    self.cliService = cliService
    self.operation = operation
    self.cliOperation = cliOperation
    self.header = header
    self.description = description
    self.isDestructive = isDestructive
  }

  /// The script module the tool's service lives in: `HSRAWSEC2`.
  public var module: String { "HSRAWS" + service }
}

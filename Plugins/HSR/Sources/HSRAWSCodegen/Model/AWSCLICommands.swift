import Foundation

/// The AWS CLI's own names for one service (`cli.tsv` beside its models):
/// the command for the service (`s3api` for `s3`), for each operation it
/// exposes and for each waiter. Read from the CLI's command table when the
/// models are pinned, so every name is exactly what `aws` accepts; an
/// operation missing here (event streams, commands the CLI replaced) is one
/// the CLI cannot run.
struct AWSCLICommands: Sendable {
  var service: String
  var operations: [String: String]
  var waiters: [String: String]

  /// Reads `cli.tsv`: `service <model> <cli>`, `operation <name> <cli>` and
  /// `waiter <name> <cli>` lines, tab-separated.
  init(_ text: String) throws {
    var service: String?
    var operations: [String: String] = [:]
    var waiters: [String: String] = [:]
    for line in text.split(separator: "\n") {
      let fields = line.split(separator: "\t").map(String.init)
      guard fields.count == 3 else { throw AWSCodegenError.malformedCLITable(String(line)) }
      switch fields[0] {
      case "service": service = fields[2]
      case "operation": operations[fields[1]] = fields[2]
      case "waiter": waiters[fields[1]] = fields[2]
      default: throw AWSCodegenError.malformedCLITable(String(line))
      }
    }
    guard let service else { throw AWSCodegenError.malformedCLITable("no service line") }
    self.service = service
    self.operations = operations
    self.waiters = waiters
  }
}

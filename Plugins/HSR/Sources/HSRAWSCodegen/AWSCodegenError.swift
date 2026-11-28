import Foundation

/// Why the AWS generator could not read its models or generate a service.
public enum AWSCodegenError: Error, Equatable, Sendable, LocalizedError {
  case modelsMissing(String)
  case unknownService(String)
  case malformedCLITable(String)
  case decompressionFailed(String, String)
  case unreadableModel(service: String, file: String, reason: String)

  public var errorDescription: String? {
    switch self {
    case .modelsMissing(let path): "The pinned AWS models are missing at \(path); run scripts/pin-aws-models.sh."
    case .unknownService(let name): "No AWS service is called \(name) in the pinned models."
    case .malformedCLITable(let line): "A cli.tsv line is malformed: \(line)"
    case .decompressionFailed(let file, let reason): "\(file) could not be decompressed: \(reason)"
    case .unreadableModel(let service, let file, let reason): "The \(service) model \(file) could not be read: \(reason)"
    }
  }
}

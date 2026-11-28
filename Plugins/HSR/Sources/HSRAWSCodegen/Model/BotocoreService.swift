import Foundation

/// botocore's `service-2.json`: a service's operations and the shapes of
/// their inputs and outputs, as far as the generator reads it. AWS's own
/// format, read as AWS ships it (AWSModels/).
struct BotocoreService: Decodable, Sendable {
  struct Metadata: Decodable, Sendable {
    var serviceId: String?
    var serviceFullName: String?
    var apiVersion: String?
  }

  struct Operation: Decodable, Sendable {
    var name: String
    var input: Reference?
    var output: Reference?
    var documentation: String?
    var deprecated: Bool?
  }

  struct Reference: Decodable, Sendable {
    var shape: String
    var documentation: String?
    var streaming: Bool?
    var deprecated: Bool?
  }

  struct Shape: Decodable, Sendable {
    var type: String
    var members: [String: Reference]?
    var required: [String]?
    var `enum`: [String]?
    var member: Reference?
    var key: Reference?
    var value: Reference?
    var documentation: String?
    var streaming: Bool?
    var exception: Bool?
    var union: Bool?
    var eventstream: Bool?
    var document: Bool?
    var deprecated: Bool?
  }

  var metadata: Metadata
  var operations: [String: Operation]
  var shapes: [String: Shape]
}

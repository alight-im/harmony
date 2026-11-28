/// Hand-made choices for one service where the model alone does not make a
/// good Swift API: resources it names by a plain member (`Bucket`), clearer
/// names for some operations, and extra Swift added to the module.
struct AWSServiceOverride: Sendable {
  /// A resource the handle API reaches by a member that holds its name.
  struct Resource: Sendable {
    /// The resource's name: `Bucket` makes `BucketHandle` and `bucket(_:)`.
    var name: String
    /// The input member that identifies it (`Bucket`, `FunctionName`).
    var member: String
  }

  var resources: [Resource] = []
  /// Operation (AWS name) → Swift function name.
  var operationNames: [String: String] = [:]
  /// Operation → the items a page yields, where the model's result key is
  /// a wrapper (`Reservations[].Instances`: instances, not reservations).
  var resultKeys: [String: String] = [:]
  /// Operation → member → the Swift default a required parameter gets.
  var defaults: [String: [String: String]] = [:]
  /// Swift source added to the service's module.
  var extras: [String] = []
}

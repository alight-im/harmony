/// Reading and removing custom endpoints and what belongs to them.
extension HarmonyRows {
  /// Whether the database has the endpoint tables. A device connected to a
  /// server from before them does not, and has no endpoints.
  public func hasEndpoints() async throws -> Bool {
    try await has(.modelEndpoints)
  }

  public func endpoints(of owner: String) async throws -> [ModelEndpointRecord] {
    guard try await hasEndpoints() else { return [] }
    return try await all(ModelEndpointRecord.self, where: [.equals("owner", owner)])
      .sorted { ($0.created, $0.endpoint) < ($1.created, $1.endpoint) }
  }

  public func endpoint(_ endpoint: String, of owner: String) async throws -> ModelEndpointRecord? {
    try await endpoints(of: owner).first { $0.endpoint == endpoint }
  }

  public func endpointRequests(of owner: String) async throws -> [ModelEndpointRequestRecord] {
    guard try await hasEndpoints() else { return [] }
    return try await all(ModelEndpointRequestRecord.self, where: [.equals("owner", owner)])
  }

  /// Removes an endpoint and its key.
  public func removeEndpoint(_ record: ModelEndpointRecord) async throws {
    try await remove(record.key)
    try await remove(ModelSecretRecord.Key(owner: record.owner, holder: record.endpoint, name: ModelSecretRecord.Name.apiKey))
  }

  /// Removes a request and the key waiting with it.
  public func removeEndpointRequest(_ record: ModelEndpointRequestRecord) async throws {
    try await remove(record.key)
    try await remove(ModelSecretRecord.Key(
      owner: record.owner, holder: record.request, name: ModelSecretRecord.Name.pendingKey))
  }

  /// Removes requests older than a sign-in may last, which ends their
  /// computer's permission to connect.
  public func removeStaleEndpointRequests(of owner: String, at now: Int64, lifetime: Int64) async throws {
    for stale in try await endpointRequests(of: owner) where now - stale.created > lifetime {
      try await removeEndpointRequest(stale)
    }
  }

  /// Removes everything a computer that is being removed held.
  public func removeEndpoints(of owner: String, on device: String) async throws {
    for record in try await endpoints(of: owner) where record.device == device {
      try await removeEndpoint(record)
    }
    for request in try await endpointRequests(of: owner) where request.device == device {
      try await removeEndpointRequest(request)
    }
  }
}

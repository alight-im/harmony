// Part of the `HSRAWS` script module: in a Work script its folder is one
// module, imported once its tools are loaded (PLUGIN_ARCHITECTURE.md,
// Tool discovery).

/// Route 53 DNS.
extension HSRAWS {
  /// Every hosted zone of the account.
  public static func hostedZones(profile: String? = nil, on machine: String? = nil) throws -> [HSRAWSHostedZone] {
    try call("route53.zones", HSRAWSRequest(profile: profile), on: machine)
  }

  /// A hosted zone's record sets, at most `limit`.
  public static func recordSets(
    zoneId: String, limit: Int = 300, profile: String? = nil, on machine: String? = nil
  ) throws -> [HSRAWSRecordSet] {
    try call("route53.records", HSRAWSRequest(profile: profile, limit: limit, zoneId: zoneId), on: machine)
  }

  /// Creates or replaces the record set `name` of `type` with `values`.
  public static func upsertRecord(
    zoneId: String, name: String, type: String, values: [String], ttl: Int = 300, profile: String? = nil,
    on machine: String? = nil
  ) throws -> HSRAWSChange {
    try call(
      "route53.upsert",
      HSRAWSRequest(profile: profile, name: name, zoneId: zoneId, recordType: type, values: values, ttl: ttl),
      on: machine)
  }

  /// Deletes the record set `name` of `type`; `values` and `ttl` must match
  /// it exactly. Destructive: the name stops answering.
  public static func deleteRecord(
    zoneId: String, name: String, type: String, values: [String], ttl: Int, profile: String? = nil,
    on machine: String? = nil
  ) throws -> HSRAWSChange {
    try call(
      "route53.delete",
      HSRAWSRequest(profile: profile, name: name, zoneId: zoneId, recordType: type, values: values, ttl: ttl),
      on: machine)
  }
}

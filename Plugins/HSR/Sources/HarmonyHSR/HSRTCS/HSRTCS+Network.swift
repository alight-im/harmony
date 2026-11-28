// Part of the `HSRTCS` script module: in a Work script its folder is one
// module, imported once its tools are loaded (PLUGIN_ARCHITECTURE.md,
// Tool discovery).

/// DNS zones and records, and metric alarms.
extension HSRTCS {
  /// The DNS zones `tcsdnsd` serves.
  public static func zones(region: String? = nil, on machine: String? = nil) throws -> [HSRTCSZone] {
    try call("dns.zones", HSRTCSRequest(region: region), on: machine)
  }

  /// A zone's records.
  public static func records(zone: String, region: String? = nil, on machine: String? = nil) throws -> [HSRTCSRecord] {
    try call("dns.records", HSRTCSRequest(region: region, zone: zone), on: machine)
  }

  /// Adds a record to a zone: `type` is `A`, `AAAA`, `CNAME`, `TXT`, `MX`,
  /// `NS`, `SRV` or `PTR`; an `A` value `instance:<id>` answers that guest's
  /// address while it runs.
  public static func createRecord(
    zone: String, name: String, type: String, value: String, ttl: Int = 30, region: String? = nil,
    on machine: String? = nil
  ) throws -> HSRTCSRecord {
    try call(
      "dns.create",
      HSRTCSRequest(region: region, name: name, value: value, zone: zone, recordType: type, ttl: ttl), on: machine)
  }

  /// Deletes a DNS record. Destructive: the name stops answering.
  public static func deleteRecord(_ id: String, region: String? = nil, on machine: String? = nil) throws -> HSRTCSDeleted {
    try call("dns.delete", HSRTCSRequest(region: region, id: id), on: machine)
  }

  /// The region's metric alarms and their state (`ok` or `alarm`).
  public static func alarms(region: String? = nil, on machine: String? = nil) throws -> [HSRTCSAlarm] {
    try call("alarms.list", HSRTCSRequest(region: region), on: machine)
  }
}

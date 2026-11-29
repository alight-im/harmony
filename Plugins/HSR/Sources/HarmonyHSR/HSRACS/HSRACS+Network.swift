// Part of the App's declared script API (PLUGIN_ARCHITECTURE.md, Script
// interfaces): `hsr-package --script-api` extracts the `HSRACS` module's
// interface from it, and the App's plugin shares its types.

/// DNS zones and records, and metric alarms.
extension HSRACS {
  /// The DNS zones the ACS DNS server serves.
  public static func zones(region: String? = nil, on machine: String? = nil) throws -> [HSRACSZone] {
    try call("dns.zones", HSRACSRequest(region: region), on: machine)
  }

  /// A zone's records.
  public static func records(zone: String, region: String? = nil, on machine: String? = nil) throws -> [HSRACSRecord] {
    try call("dns.records", HSRACSRequest(region: region, zone: zone), on: machine)
  }

  /// Adds a record to a zone: `type` is `A`, `AAAA`, `CNAME`, `TXT`, `MX`,
  /// `NS`, `SRV` or `PTR`; an `A` value `instance:<id>` answers that guest's
  /// address while it runs.
  public static func createRecord(
    zone: String, name: String, type: String, value: String, ttl: Int = 30, region: String? = nil,
    on machine: String? = nil
  ) throws -> HSRACSRecord {
    try call(
      "dns.create",
      HSRACSRequest(region: region, name: name, value: value, zone: zone, recordType: type, ttl: ttl), on: machine)
  }

  /// Deletes a DNS record. Destructive: the name stops answering.
  public static func deleteRecord(_ id: String, region: String? = nil, on machine: String? = nil) throws -> HSRACSDeleted {
    try call("dns.delete", HSRACSRequest(region: region, id: id), on: machine)
  }

  /// The region's metric alarms and their state (`ok` or `alarm`).
  public static func alarms(region: String? = nil, on machine: String? = nil) throws -> [HSRACSAlarm] {
    try call("alarms.list", HSRACSRequest(region: region), on: machine)
  }
}

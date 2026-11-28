// Part of the `HSRAWS` script module: in a Work script its folder is one
// module, imported once its tools are loaded (PLUGIN_ARCHITECTURE.md,
// Tool discovery).
#if HSR_PLUGIN_MODULE
  import HarmonyHSR
#endif

/// S3: buckets, objects, copies and presigned links.
extension HSRAWS {
  /// Every bucket of the account.
  public static func buckets(region: String? = nil, profile: String? = nil, on machine: String? = nil) throws -> [HSRAWSBucket] {
    try call("s3.buckets", HSRAWSRequest(region: region, profile: profile), on: machine)
  }

  /// A bucket's objects under `prefix`, at most `limit`.
  public static func objects(
    bucket: String, prefix: String = "", limit: Int = 200, region: String? = nil, profile: String? = nil,
    on machine: String? = nil
  ) throws -> [HSRAWSObject] {
    try call(
      "s3.objects", HSRAWSRequest(region: region, profile: profile, bucket: bucket, prefix: prefix, limit: limit),
      on: machine)
  }

  /// Copies between S3 and the Work folder, or within S3 (`aws s3 cp`):
  /// each side an `s3://bucket/key` URI or a path inside the Work folder.
  /// `recursive` copies every object under a prefix. Overwrites the destination.
  public static func s3Copy(
    from source: String, to destination: String, recursive: Bool = false, region: String? = nil,
    profile: String? = nil, on machine: String? = nil
  ) throws -> HSRCommandResult {
    try call(
      "s3.copy",
      HSRAWSRequest(
        region: region, profile: profile, source: source, destination: destination, recursive: recursive),
      on: machine)
  }

  /// A presigned GET URL for an `s3://` object, valid `expiresIn` seconds
  /// (at most 7 days): anyone holding it can read the object.
  public static func presign(
    _ uri: String, expiresIn: Int = 3600, region: String? = nil, profile: String? = nil, on machine: String? = nil
  ) throws -> String {
    try call("s3.presign", HSRAWSRequest(region: region, profile: profile, uri: uri, expiresIn: expiresIn), on: machine)
  }

  /// Deletes an `s3://` object, or with `recursive` every object under the
  /// prefix (`aws s3 rm`). Destructive: unversioned objects are gone.
  public static func s3Remove(
    _ uri: String, recursive: Bool = false, region: String? = nil, profile: String? = nil, on machine: String? = nil
  ) throws -> HSRCommandResult {
    try call("s3.remove", HSRAWSRequest(region: region, profile: profile, recursive: recursive, uri: uri), on: machine)
  }
}

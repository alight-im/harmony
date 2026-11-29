// Part of the App's declared script API (PLUGIN_ARCHITECTURE.md, Script
// interfaces): `hsr-package --script-api` extracts the `HSRACS` module's
// interface from it, and the App's plugin shares its types.

/// Vaults: versioned file storage.
extension HSRACS {
  /// The region's vaults, optionally only one project's.
  public static func vaults(project: String? = nil, region: String? = nil, on machine: String? = nil) throws -> [HSRACSVault] {
    try call("vaults.list", HSRACSRequest(region: region, project: project), on: machine)
  }

  /// The files and folders directly inside `path` of a vault ("" for its root).
  public static func files(
    vault: String, path: String = "", region: String? = nil, on machine: String? = nil
  ) throws -> [HSRACSFileEntry] {
    try call("files.list", HSRACSRequest(region: region, vault: vault, path: path), on: machine)
  }

  /// Uploads a Work-folder file to `path` in a vault, as the file's newest version.
  public static func upload(
    _ localPath: String, vault: String, path: String, region: String? = nil, on machine: String? = nil
  ) throws -> HSRACSFile {
    try call("files.upload", HSRACSRequest(region: region, vault: vault, path: path, localPath: localPath), on: machine)
  }

  /// Downloads the newest version of a vault file into the Work folder at `localPath`.
  public static func download(
    vault: String, path: String, to localPath: String, region: String? = nil, on machine: String? = nil
  ) throws -> HSRACSDownload {
    try call("files.download", HSRACSRequest(region: region, vault: vault, path: path, localPath: localPath), on: machine)
  }

  /// A text file's newest version, read straight from the vault.
  public static func readFile(vault: String, path: String, region: String? = nil, on machine: String? = nil) throws -> String {
    try call("files.read", HSRACSRequest(region: region, vault: vault, path: path), on: machine)
  }

  /// Mints an expiring public link to a vault file (1 minute to 7 days):
  /// anyone holding the link can read the file until it expires.
  public static func shareLink(
    vault: String, path: String, ttlSeconds: Int = 3600, region: String? = nil, on machine: String? = nil
  ) throws -> HSRACSShareLink {
    try call("files.share", HSRACSRequest(region: region, vault: vault, path: path, ttlSeconds: ttlSeconds), on: machine)
  }
}

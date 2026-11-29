// Part of the App's declared script API (PLUGIN_ARCHITECTURE.md, Script
// interfaces): `hsr-package --script-api` extracts the `HSRACS` module's
// interface from it, and the App's plugin shares its types.

/// Compute capacity: virtual CPUs, memory and storage.
public struct HSRACSCapacity: Codable, Sendable, Equatable {
  /// Virtual CPUs.
  public var cpus: Int
  /// Memory in MiB.
  public var memoryMib: Int
  /// Storage in GiB.
  public var storageGib: Int

  /// A Capacity from its parts.
  public init(cpus: Int, memoryMib: Int, storageGib: Int) {
    self.cpus = cpus
    self.memoryMib = memoryMib
    self.storageGib = storageGib
  }
}

// Part of the `HSRACS` script module: in a Work script its folder is one
// module, imported once its tools are loaded (PLUGIN_ARCHITECTURE.md,
// Tool discovery).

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

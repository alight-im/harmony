// HSR script SDK: part of the HarmonyHSR module every Work script imports.

/// The options of one App call, set in any order (PLUGIN_ARCHITECTURE.md,
/// Order-free calls). Swift requires labeled arguments in declaration order,
/// and models get long orders wrong, so a function with many options takes
/// one request value instead: made with `init()`, every field defaulted,
/// and changed field by field, by setting its `var`s or with the modifier
/// Harmony writes for each field, which answers a changed copy:
///
/// ```swift
/// try HSRSwift.build(HSRSwift.Build().product("x").toolchain(.swiftly("6.4.2")))
/// ```
///
/// An App declares a request as a structure conforming to `HSRRequest` whose
/// stored properties all have initial values (an optional's is nil), with a
/// public `init() {}`. Its interface carries the fields only (`request`
/// kind); the module Harmony writes from it adds the modifiers and no
/// memberwise initializer.
public protocol HSRRequest: Codable, Sendable {
  /// A request with every field at its default.
  init()
}

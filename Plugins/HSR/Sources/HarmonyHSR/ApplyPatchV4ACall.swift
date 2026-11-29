// HSR script SDK: part of the HarmonyHSR module every Work script imports.

/// Applies a V4A patch (the patch format GPT-family models write) to files
/// in the selected Work folder, from a script: the host checks the whole
/// patch against the files before it changes any (``HSRApplyPatchV4A``).
public enum ApplyPatchV4A {
  /// Applies `patch`, from `*** Begin Patch` to `*** End Patch`: its Add
  /// File, Delete File, Update File and Move to hunks, all or none; every
  /// path stays inside the Work folder. Answers what changed.
  public static func apply(_ patch: String) throws -> String {
    try HSRRemoteCall.call(plugin: "HSR", operation: "text.applyPatchV4A", request: [patch], as: String.self)
  }
}

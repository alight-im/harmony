// HSR script SDK: part of the HarmonyHSR module every Work script imports.
extension HSR {
  /// The skills of the Work folder (PLUGIN_ARCHITECTURE.md, Skills).
  public static var skills: HSRSkills { HSRSkills() }
}

/// The skills of the Work folder: a folder each under `skills/` or
/// `.agents/skills/`, with a `SKILL.md`.
public struct HSRSkills: Sendable {
  /// Gives the model the whole `SKILL.md` of the skill `name`, after what
  /// the script shows and never cut, however long the skill is.
  ///
  /// Like ``HSR/loadTools(_:)`` it answers the model why a skill could not be
  /// launched rather than throw, so a call needs no `try` and no ``Show``.
  public func launch(_ name: String) {
    do {
      _ = try HSRRemoteCall.call(plugin: "HSR", operation: "skills.launch", request: [name], as: Bool.self)
      print("Launched the skill \(name). Its whole text is below.")
    } catch {
      print("Launching the skill \(name) failed: \(error)")
    }
  }
}

import HarmonyCore
import HarmonyClient
/// What a project's menu asks the person before acting
/// (``ProjectMenuItems``, ``ProjectPrompts``).
enum ProjectPrompt: Hashable, Identifiable {
  case rename
  case delete

  var id: Self { self }
}

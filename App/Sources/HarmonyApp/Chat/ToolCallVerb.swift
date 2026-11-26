/// What a tool does, for the activity sheet's wording ("Ran 2 commands").
enum ToolCallVerb: Hashable {
  case script, patch, patchAndRun, search, tool

  /// The verb for the tool named `toolName`.
  init(toolName: String) {
    switch toolName {
    case "run_script": self = .script
    case "patch_and_run_script": self = .patchAndRun
    case "apply_patch_v4a": self = .patch
    case "web_search", "search", "search_conversations", "grep": self = .search
    default: self = .tool
    }
  }

  /// "Ran", "Read" and so on.
  var past: String {
    switch self {
    case .script: "Ran"
    case .patch: "Patched"
    case .patchAndRun: "Patched and ran"
    case .search: "Searched"
    case .tool: "Used"
    }
  }

  /// What the tool works on, singular.
  var noun: String {
    switch self {
    case .script, .patchAndRun: "script"
    case .patch: "file"
    case .search: "source"
    case .tool: "tool"
    }
  }

  /// What the tool works on, plural.
  var plural: String { noun + "s" }
}

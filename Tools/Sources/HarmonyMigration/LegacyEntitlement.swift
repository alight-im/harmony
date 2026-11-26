/// Entitlement names as V1 reads them (`entitlement_name` in `Core/src/accounts.cpp`).
enum LegacyEntitlement {
  private static let prefix = "com.harmony.ai."
  private static let renamed: [String: String] = [
    "attachments": "file_attachments", "files": "file_attachments", "web": "web_search",
    "voice": "voice_input", "vision": "image_input", "work": "work_mode",
    "tunnel": "machine_tunnel", "vm": "cloud_vm", "images": "image_generation",
    "accounts": "multi_accounts", "model_settings": "background_models",
    "backfill": "memory_backfill", "developer": "developer_tools", "host": "host_machine",
  ]

  /// The full name of an entitlement written in any of V1's spellings.
  static func name(_ name: String) -> String {
    let short = name.hasPrefix(prefix) ? String(name.dropFirst(prefix.count)) : name
    return prefix + (renamed[short] ?? short)
  }

  /// The names in a list of texts, normalized.
  static func names(_ list: LegacyValue?) -> [String] {
    (list?.items ?? []).map { name($0.textValue) }
  }
}

extension LegacyValue {
  /// The text of a text value, else an empty string (V1's `as_text`).
  var textValue: String {
    if case .text(let text) = self { return text }
    return ""
  }
}

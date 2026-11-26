/// Checks on V1 ids before they are used in a path or a key.
enum LegacyID {
  /// Whether `id` is safe as a file name: 1 to 64 characters, lowercase hex digits and dashes
  /// (`store_valid_id` in `Core/src/store.cpp`).
  static func isValid(_ id: String) -> Bool {
    guard !id.isEmpty, id.utf8.count <= 64 else { return false }
    return id.utf8.allSatisfy { ($0 >= 0x30 && $0 <= 0x39) || ($0 >= 0x61 && $0 <= 0x66) || $0 == 0x2D }
  }
}

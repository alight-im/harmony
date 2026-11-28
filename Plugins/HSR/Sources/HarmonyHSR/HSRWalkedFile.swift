#if !os(WASI)
  /// One regular file a host-side search or find walk found below its
  /// search root, with the paths the operation reports and matches it by.
  struct HSRWalkedFile: Sendable {
    /// The file's absolute path as the walk reached it, through any
    /// symlinked folder on the way, unresolved.
    let path: String
    /// The path relative to the Work folder, as results report it.
    let pathInWork: String
    /// The path relative to the search root, which globs are matched against.
    let pathInSearch: String
  }
#endif

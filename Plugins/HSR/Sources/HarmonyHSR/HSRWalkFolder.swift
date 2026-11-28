#if !os(WASI)
  /// One directory a host-side search or find walk is about to list: where
  /// it is reached, where it really is, and the path prefixes its entries
  /// are reported under.
  struct HSRWalkFolder: Sendable {
    /// The directory's absolute path as the walk reached it, symlinks
    /// unresolved.
    let path: String
    /// Its path with every symlink resolved, which keeps a directory reached
    /// twice from being walked twice.
    let resolvedPath: String
    /// The prefix of its entries' paths relative to the Work folder: empty
    /// for the Work folder itself, otherwise ending in `/`.
    let pathInWork: String
    /// The prefix of its entries' paths relative to the search root: empty
    /// for the search root itself, otherwise ending in `/`.
    let pathInSearch: String

    /// The absolute path of its entry `name`, as the walk reaches it.
    func path(of name: String) -> String {
      path.hasSuffix("/") ? path + name : path + "/" + name
    }

    /// The resolved path of its entry `name` when that entry is no symlink.
    func resolvedPath(of name: String) -> String {
      resolvedPath.hasSuffix("/") ? resolvedPath + name : resolvedPath + "/" + name
    }
  }
#endif

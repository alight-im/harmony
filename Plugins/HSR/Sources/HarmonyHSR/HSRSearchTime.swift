// HSR script SDK: part of the HarmonyHSR module every Work script imports.
#if !os(WASI)
  /// How long one search may take. A Work folder can hold more folders than
  /// can be listed while someone waits; what a search did not get to is in its
  /// result's ``HSRUnsearched``.
  struct HSRSearchTime: Sendable {
    /// The time for listing folders, counted from the start of the search.
    var listing: Duration
    /// The time for the whole search, listing included.
    var whole: Duration

    static let standard = HSRSearchTime(listing: .seconds(20), whole: .seconds(45))
  }
#endif

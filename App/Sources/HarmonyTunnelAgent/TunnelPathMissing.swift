/// A file tool was called without the path it needs.
struct TunnelPathMissing: Error, CustomStringConvertible {
  var description: String { "Give a path." }
}

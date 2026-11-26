/// The system a tunnel computer runs (docs/DATA.md, Tunnel).
public enum TunnelPlatform: String, Codable, Sendable, CaseIterable {
  case macOS
  case linux
  case windows
}

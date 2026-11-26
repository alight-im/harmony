import Foundation

/// The text a pairing QR code carries.
enum TunnelPairingLink {
  static func url(code: String) -> String { "harmonyai://pair?code=\(code)" }

  static func code(from text: String) -> String? {
    if let components = URLComponents(string: text), components.scheme == "harmonyai",
      let code = components.queryItems?.first(where: { $0.name == "code" })?.value
    {
      return code
    }
    let digits = text.filter(\.isNumber)
    return digits.count == 6 ? digits : nil
  }
}

import Foundation

extension Data {
  /// Decodes base64url text (RFC 4648 §5), with or without padding.
  init?(base64URLEncoded text: String) {
    var base64 = text.replacing("-", with: "+").replacing("_", with: "/")
    base64 += String(repeating: "=", count: (4 - base64.count % 4) % 4)
    self.init(base64Encoded: base64)
  }

  /// The data as unpadded base64url text.
  var base64URLEncodedString: String {
    base64EncodedString()
      .replacing("+", with: "-")
      .replacing("/", with: "_")
      .replacing("=", with: "")
  }
}

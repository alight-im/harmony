import Foundation

extension Data {
  /// The data as unpadded base64url text, as a JWT spells its parts.
  var base64URL: String {
    base64EncodedString().replacing("+", with: "-").replacing("/", with: "_").replacing("=", with: "")
  }
}

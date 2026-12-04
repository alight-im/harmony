import Crypto
import Foundation

/// One file of an image layer: where it goes in the image and its bytes.
public struct ImageLayerFile: Sendable, Equatable {
  /// The absolute path in the image, such as `/usr/local/bin/harmony`.
  public var path: String
  public var contents: Data
  /// The file's permission bits, such as `0o755` for a program.
  public var mode: Int

  public init(path: String, contents: Data, mode: Int) {
    self.path = path
    self.contents = contents
    self.mode = mode
  }
}

/// An uncompressed OCI layer (`application/vnd.oci.image.layer.v1.tar`):
/// a POSIX ustar archive of the files and the folders above them, owned by
/// root, in a fixed order with a fixed time, so the same files always make
/// the same digest (Infrastructure: Containers, Images).
public struct ImageLayer: Sendable {
  public static let mediaType = "application/vnd.oci.image.layer.v1.tar"

  public let bytes: Data

  /// The layer's `sha256:` digest, which is also its diff id (uncompressed).
  public var digest: String { "sha256:" + SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined() }

  public init(files: [ImageLayerFile]) throws {
    var folders = Set<String>()
    for file in files {
      var parent = (file.path as NSString).deletingLastPathComponent
      while parent != "/" && !parent.isEmpty {
        folders.insert(parent)
        parent = (parent as NSString).deletingLastPathComponent
      }
    }
    var archive = Data()
    for folder in folders.sorted() {
      archive += try Self.header(name: String(folder.dropFirst()) + "/", size: 0, mode: 0o755, type: "5")
    }
    for file in files.sorted(by: { $0.path < $1.path }) {
      guard file.path.hasPrefix("/"), !file.path.hasSuffix("/") else { throw ImageLayerError.badPath(file.path) }
      archive += try Self.header(name: String(file.path.dropFirst()), size: file.contents.count, mode: file.mode, type: "0")
      archive += file.contents
      archive += Data(count: (512 - file.contents.count % 512) % 512)
    }
    archive += Data(count: 1024)
    bytes = archive
  }

  /// A 512-byte ustar header; long names use the 155-byte prefix field.
  private static func header(name: String, size: Int, mode: Int, type: Character) throws -> Data {
    var path = Array(name.utf8)
    var prefix: [UInt8] = []
    if path.count > 100 {
      guard let cut = path.prefix(155).lastIndex(of: UInt8(ascii: "/")), path.count - cut - 1 <= 100 else {
        throw ImageLayerError.nameTooLong(name)
      }
      prefix = Array(path[..<cut])
      path = Array(path[(cut + 1)...])
    }
    var header = [UInt8](repeating: 0, count: 512)
    func put(_ bytes: [UInt8], at offset: Int) { for (index, byte) in bytes.enumerated() { header[offset + index] = byte } }
    func octal(_ value: Int, width: Int) -> [UInt8] {
      Array(String(value, radix: 8).leftPadded(to: width - 1).utf8) + [0]
    }
    put(path, at: 0)
    put(octal(mode, width: 8), at: 100)
    put(octal(0, width: 8), at: 108)
    put(octal(0, width: 8), at: 116)
    put(octal(size, width: 12), at: 124)
    put(octal(0, width: 12), at: 136)
    put(Array(repeating: UInt8(ascii: " "), count: 8), at: 148)
    put([UInt8(type.asciiValue ?? 48)], at: 156)
    put(Array("ustar".utf8) + [0], at: 257)
    put(Array("00".utf8), at: 263)
    put(prefix, at: 345)
    let checksum = header.reduce(0) { $0 + Int($1) }
    put(Array(String(checksum, radix: 8).leftPadded(to: 6).utf8) + [0, UInt8(ascii: " ")], at: 148)
    return Data(header)
  }
}

/// Why a layer could not be written.
public enum ImageLayerError: Error, CustomStringConvertible, Equatable {
  case badPath(String)
  case nameTooLong(String)

  public var description: String {
    switch self {
    case .badPath(let path): "\(path) is not an absolute file path"
    case .nameTooLong(let name): "\(name) is too long for a ustar archive"
    }
  }
}

extension String {
  fileprivate func leftPadded(to width: Int) -> String {
    count >= width ? self : String(repeating: "0", count: width - count) + self
  }
}

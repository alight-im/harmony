/// Convert local files in the selected Work folder. Use a new relative path for every output.
public enum HSRFileToolbox {
  /// List supported outputs for a lowercase input extension such as mp3 or tar.gz.
  /// This operation reads no files. An unsupported extension returns an empty list.
  public static func formats(_ input: String) throws -> [String] {
    try HSRRemoteCall.call(plugin: "file-toolbox", operation: "formats",
      request: HSRFileToolboxRequest(input: input), as: [String].self)
  }

  /// Convert a local file using its input and output extensions. Use formats first to discover valid pairs.
  public static func convert(input: String, output: String) throws -> HSRFileOutput {
    try write("convert", HSRFileToolboxRequest(input: input, output: output))
  }

  /// Report the input's format, byte count and image dimensions when known.
  public static func inspect(input: String) throws -> HSRFileInfo {
    try HSRRemoteCall.call(plugin: "file-toolbox", operation: "inspect",
      request: HSRFileToolboxRequest(input: input), as: HSRFileInfo.self)
  }

  /// Convert an image to a selected format. The extension must match. Quality ranges from 1 to 100.
  public static func image(
    input: String, output: String, format: HSRImageFormat, quality: Int = 90
  ) throws -> HSRFileOutput {
    try write("image", HSRFileToolboxRequest(input: input, output: output, format: format, quality: quality))
  }

  /// Assemble one PDF from 1 to 16 local images in the order supplied.
  public static func pdf(inputs: [String], output: String, quality: Int = 90) throws -> HSRFileOutput {
    try write("pdf", HSRFileToolboxRequest(inputs: inputs, output: output, quality: quality))
  }

  /// Encode bytes into a new local file without sending the file contents to the model.
  public static func encode(input: String, output: String, encoding: HSRFileEncoding) throws -> HSRFileOutput {
    try write("encode", HSRFileToolboxRequest(input: input, output: output, encoding: encoding))
  }

  /// Decode an encoded or compressed file into a fresh output. Never execute decoded data.
  public static func decode(input: String, output: String, encoding: HSRFileEncoding) throws -> HSRFileOutput {
    try write("decode", HSRFileToolboxRequest(input: input, output: output, encoding: encoding))
  }

  private static func write(_ operation: String, _ input: HSRFileToolboxRequest) throws -> HSRFileOutput {
    try HSRRemoteCall.call(plugin: "file-toolbox", operation: operation, request: input, as: HSRFileOutput.self)
  }
}

/// Output image formats. JPEG XL uses the native JPEG XL codec.
public enum HSRImageFormat: String, Codable, CaseIterable, Sendable {
  case png, jpeg, webp, tiff, bmp, gif, avif, jxl
}

/// Byte encodings or compression explicitly selected by the caller.
public enum HSRFileEncoding: String, Codable, CaseIterable, Sendable {
  case base64, base64url, hex, percent, gzip
}

/// Technical metadata without file contents or embedded tags.
public struct HSRFileInfo: Codable, Equatable, Sendable {
  /// Work-folder-relative input name.
  public let path: String
  /// Input size in bytes.
  public let bytes: Int64
  /// Detected format.
  public let format: String
  /// Image width in pixels, if known.
  public let width: Int?
  /// Image height in pixels, if known.
  public let height: Int?
}

/// A finished local conversion.
public struct HSRFileOutput: Codable, Equatable, Sendable {
  /// Work-folder-relative output name.
  public let path: String
  /// Output size in bytes.
  public let bytes: Int64
  /// Output format.
  public let format: String
}

/// Arguments for one named file operation.
public struct HSRFileToolboxRequest: Codable, Equatable, Sendable {
  public let input: String?
  public let inputs: [String]?
  public let output: String?
  public let format: HSRImageFormat?
  public let quality: Int?
  public let encoding: HSRFileEncoding?

  /// PDF uses ordered inputs. Every other operation uses a single input.
  public init(
    input: String? = nil, inputs: [String]? = nil, output: String? = nil,
    format: HSRImageFormat? = nil, quality: Int? = nil, encoding: HSRFileEncoding? = nil
  ) {
    self.input = input
    self.inputs = inputs
    self.output = output
    self.format = format
    self.quality = quality
    self.encoding = encoding
  }
}

/// Only named file conversions can reach the host.
public enum HSRFileConversion: Equatable, Sendable {
  case formats(String)
  case convert(String, String)
  case inspect(String)
  case image(String, String, HSRImageFormat, Int)
  case pdf([String], String, Int)
  case encode(String, String, HSRFileEncoding)
  case decode(String, String, HSRFileEncoding)
}

extension HSRFileToolboxRequest {
  /// A file extension is a short lowercase identifier, never a path or a command.
  public static func isFileExtension(_ value: String) -> Bool {
    guard !value.isEmpty, value.utf8.count <= 32 else { return false }
    let parts = value.utf8.split(separator: 46, omittingEmptySubsequences: false)
    return parts.count <= 2 && parts.allSatisfy { part in
      !part.isEmpty && part.allSatisfy { (97...122).contains($0) || (48...57).contains($0) }
    }
  }

  /// Check the selected conversion and its arguments before transport.
  public func validate(operation: String) throws {
    _ = try checked(operation: operation)
  }

  /// Validate the shape, size limits and path syntax at both ends of the call.
  public func checked(operation: String) throws -> HSRFileConversion {
    let invalid = HSRToolError.missingArgument("the documented fields and limits for HSRFileToolbox." + operation)
    guard input.map(WorkToolboxPath.relative) != false, output.map(WorkToolboxPath.relative) != false else {
      throw HSRToolError.missingArgument("file names relative to the selected Work folder")
    }
    if operation == "formats" {
      guard let input, Self.isFileExtension(input), self == Self(input: input) else { throw invalid }
      return .formats(input)
    }
    if operation == "inspect" {
      guard let input, self == Self(input: input) else { throw invalid }
      return .inspect(input)
    }
    guard let output, input != output else { throw invalid }
    if operation == "pdf" {
      guard let inputs, (1...16).contains(inputs.count), inputs.allSatisfy(WorkToolboxPath.relative),
            !inputs.contains(output), output.lowercased().hasSuffix(".pdf"), let quality, (1...100).contains(quality),
            self == Self(inputs: inputs, output: output, quality: quality) else { throw invalid }
      return .pdf(inputs, output, quality)
    }
    guard let input else { throw invalid }
    switch operation {
    case "convert":
      guard self == Self(input: input, output: output) else { throw invalid }
      return .convert(input, output)
    case "image":
      guard let format, let quality, (1...100).contains(quality),
            self == Self(input: input, output: output, format: format, quality: quality) else { throw invalid }
      let name = output.lowercased()
      guard name.hasSuffix("." + format.rawValue) || (format == .jpeg && name.hasSuffix(".jpg"))
        || (format == .tiff && name.hasSuffix(".tif")) else {
        throw HSRToolError.missingArgument("an output name ending in ." + format.rawValue)
      }
      return .image(input, output, format, quality)
    case "encode", "decode":
      guard let encoding, self == Self(input: input, output: output, encoding: encoding) else { throw invalid }
      return operation == "encode" ? .encode(input, output, encoding) : .decode(input, output, encoding)
    default: throw HSRToolError.unsupported(app: "file-toolbox", operation: operation)
    }
  }
}

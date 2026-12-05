/// A validated, named video action. A command string, flags, a host path
/// or an arbitrary filter cannot be represented here.
public enum HSRVideoOperation: Equatable, Sendable {
  case inspect
  case thumbnail(String, Double, Int)
  case contactSheet(String, Double, Double?, Int, Int, Int)
  case sample(String, Double, Double, Int, Int)
  case trim(String, Double, Double)
  case crop(String, Int, Int, Int, Int)
  case proxy(String, Int)
  case transcode(String)
  case extractAudio(String)
}

extension HSRVideoRequest {
  /// Validate the shape and bounds before transport. The host checks again
  /// and opens the file relative to its own pinned directory.
  public func validate(operation: String) throws {
    _ = try checked(operation: operation)
  }

  /// Materialize only the arguments appropriate to this particular operation.
  public func checked(operation: String) throws -> HSRVideoOperation {
    guard WorkToolboxPath.relative(input), output.map(WorkToolboxPath.relative) != false, output != input else {
      throw HSRToolError.missingArgument("distinct local file names relative to the selected Work folder")
    }
    let invalid = HSRToolError.missingArgument("the documented fields and limits for HSRVideoToolbox." + operation)
    if operation == "inspect" {
      guard self == Self(input: input) else { throw invalid }
      return .inspect
    }
    guard let output else { throw invalid }
    let ext = output.split(separator: ".").last?.lowercased()
    // The host seeks and cuts at microsecond precision, with an exclusive end.
    if let start, !start.isFinite || start < 0 || (start * 1_000_000).rounded() >= 7_200_000_000 { throw invalid }
    if let duration, !duration.isFinite || duration < 0.000001 || duration + (start ?? 0) > 7200 { throw invalid }
    switch operation {
    case "thumbnail":
      guard ext == "jpg" || ext == "jpeg", let start, let width, (64...1920).contains(width),
            self == Self(input: input, output: output, start: start, width: width) else { throw invalid }
      return .thumbnail(output, start, width)
    case "contactSheet":
      guard ext == "jpg" || ext == "jpeg", let start, start <= 7200 - 0.000001, let columns, let rows, let width,
            (1...8).contains(columns), (1...8).contains(rows), columns * rows <= 36, (64...640).contains(width),
            self == Self(input: input, output: output, start: start, duration: duration, columns: columns,
                         rows: rows, width: width) else { throw invalid }
      return .contactSheet(output, start, duration, columns, rows, width)
    case "sample":
      guard ext == "jpg" || ext == "jpeg", let start, let duration, let frames, let width,
            (1...36).contains(frames), (64...640).contains(width),
            self == Self(input: input, output: output, start: start, duration: duration,
                         frames: frames, width: width) else { throw invalid }
      return .sample(output, start, duration, frames, width)
    case "trim":
      guard ext == "mp4", let start, let duration, duration <= 600,
            self == Self(input: input, output: output, start: start, duration: duration) else { throw invalid }
      return .trim(output, start, duration)
    case "crop":
      guard ext == "mp4", let x, let y, let width, let height,
            [x, y, width, height].allSatisfy({ (0...4096).contains($0) && $0.isMultiple(of: 2) }),
            width > 0, height > 0, x + width <= 4096, y + height <= 4096,
            self == Self(input: input, output: output, x: x, y: y, width: width, height: height) else { throw invalid }
      return .crop(output, x, y, width, height)
    case "proxy":
      guard ext == "mp4", let width, (64...1920).contains(width), width.isMultiple(of: 2),
            self == Self(input: input, output: output, width: width) else { throw invalid }
      return .proxy(output, width)
    case "transcode":
      guard ext == "mp4", self == Self(input: input, output: output) else { throw invalid }
      return .transcode(output)
    case "extractAudio":
      guard ext == "m4a", self == Self(input: input, output: output) else { throw invalid }
      return .extractAudio(output)
    default: throw HSRToolError.unsupported(app: "video-toolbox", operation: operation)
    }
  }

}

enum WorkToolboxPath {
  static func relative(_ name: String) -> Bool {
    let path = name.utf8
    guard !path.isEmpty, path.count <= 1024, path.allSatisfy({ $0 >= 32 && $0 != 127 && $0 != 58 && $0 != 92 }) else {
      return false
    }
    let parts = path.split(separator: 47, omittingEmptySubsequences: false)
    return parts.count <= 32 && parts.allSatisfy {
      !$0.isEmpty && $0.count <= 255 && !$0.elementsEqual(".".utf8) && !$0.elementsEqual("..".utf8)
    }
  }
}

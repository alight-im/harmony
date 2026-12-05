/// Inspect a video or create a new media file in the current Work folder.
/// Times are seconds. Use a fresh relative path for every output.
public enum HSRVideoToolbox {
  /// Read duration, frame dimensions, codecs and size without exporting a file.
  public static func inspect(input: String) throws -> HSRVideoInfo {
    try HSRRemoteCall.call(plugin: "video-toolbox", operation: "inspect",
      request: HSRVideoRequest(input: input), as: HSRVideoInfo.self)
  }

  /// Save a single JPEG at the given time. Width is 64...1920 pixels.
  public static func thumbnail(input: String, output: String, at: Double = 0, width: Int = 640) throws -> HSRVideoOutput {
    try export("thumbnail", HSRVideoRequest(input: input, output: output, start: at, width: width))
  }

  /// Options for surveying a clip. Leave duration unset to sample to its end.
  public struct Sheet: HSRRequest {
    /// First second of the range.
    public var start: Double = 0
    /// Range length in seconds.
    public var duration: Double?
    /// One to eight columns.
    public var columns: Int = 4
    /// One to eight rows. Use at most 36 frames in total.
    public var rows: Int = 3
    /// Cell width from 64 to 640 pixels.
    public var width: Int = 240

    /// Start with a four-by-three overview.
    public init() {}
  }

  /// Survey a clip or interval in a JPEG grid of at most 36 frames. Width is per cell.
  public static func contactSheet(
    input: String, output: String, sheet: Sheet = Sheet()
  ) throws -> HSRVideoOutput {
    try export("contactSheet", HSRVideoRequest(input: input, output: output, start: sheet.start,
      duration: sheet.duration, columns: sheet.columns, rows: sheet.rows, width: sheet.width))
  }

  /// Inspect a passage closely in a JPEG grid of up to 36 frames. Width is per cell.
  public static func sample(
    input: String, output: String, start: Double, duration: Double, frames: Int = 8, width: Int = 320
  ) throws -> HSRVideoOutput {
    try export("sample", HSRVideoRequest(input: input, output: output, start: start,
      duration: duration, frames: frames, width: width))
  }

  /// Export a rectangular region to MP4. Use even pixel coordinates and dimensions.
  public static func crop(
    input: String, output: String, x: Int, y: Int, width: Int, height: Int
  ) throws -> HSRVideoOutput {
    try export("crop", HSRVideoRequest(input: input, output: output, x: x, y: y, width: width, height: height))
  }

  /// Export a passage lasting at most 600 seconds as MP4.
  public static func trim(input: String, output: String, start: Double, duration: Double) throws -> HSRVideoOutput {
    try export("trim", HSRVideoRequest(input: input, output: output, start: start, duration: duration))
  }

  /// Convert a clip up to ten minutes long to an MP4 with H.264 video.
  public static func transcode(input: String, output: String) throws -> HSRVideoOutput {
    try export("transcode", HSRVideoRequest(input: input, output: output))
  }

  /// Make a scaled MP4 preview. Use an even width from 64 to 1920 pixels.
  public static func proxy(input: String, output: String, width: Int = 960) throws -> HSRVideoOutput {
    try export("proxy", HSRVideoRequest(input: input, output: output, width: width))
  }

  /// Write the audio track of a clip up to ten minutes long to an M4A file.
  public static func extractAudio(input: String, output: String) throws -> HSRVideoOutput {
    try export("extractAudio", HSRVideoRequest(input: input, output: output))
  }

  private static func export(_ operation: String, _ input: HSRVideoRequest) throws -> HSRVideoOutput {
    try HSRRemoteCall.call(plugin: "video-toolbox", operation: operation, request: input, as: HSRVideoOutput.self)
  }
}

/// Technical metadata only. File tags and attachment content are excluded.
public struct HSRVideoInfo: Codable, Equatable, Sendable {
  /// Play time in seconds.
  public let duration: Double
  /// Frame width in pixels.
  public let width: Int
  /// Frame height in pixels.
  public let height: Int
  /// Name of the selected video codec.
  public let videoCodec: String
  /// Audio codec, if an audio stream is present.
  public let audioCodec: String?
  /// Average frames per second, when known.
  public let frameRate: Double?
  /// File size in bytes.
  public let bytes: Int64
}

/// A new file in the selected folder.
public struct HSRVideoOutput: Codable, Equatable, Sendable {
  /// Work-folder-relative output path.
  public let path: String
  /// Size in bytes.
  public let bytes: Int64
  /// Sample times in seconds, in reading order for a grid.
  public let timestamps: [Double]
}

/// The fixed video operation payload. The host chooses the Work folder and media tools.
public struct HSRVideoRequest: Codable, Equatable, Sendable {
  public let input: String
  public let output: String?
  public let start: Double?
  public let duration: Double?
  public let columns: Int?
  public let rows: Int?
  public let frames: Int?
  public let x: Int?
  public let y: Int?
  public let width: Int?
  public let height: Int?

  /// Constructs the request for a single named operation.
  public init(
    input: String, output: String? = nil, start: Double? = nil, duration: Double? = nil,
    columns: Int? = nil, rows: Int? = nil, frames: Int? = nil, x: Int? = nil, y: Int? = nil,
    width: Int? = nil, height: Int? = nil
  ) {
    self.input = input
    self.output = output
    self.start = start
    self.duration = duration
    self.columns = columns
    self.rows = rows
    self.frames = frames
    self.x = x
    self.y = y
    self.width = width
    self.height = height
  }
}

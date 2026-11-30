import AI
import Foundation

/// What the model requests the current task makes are for: set by the
/// worker around a reply, a title, a memory job, … and read by the
/// recorder when the harness reports a request (docs/USAGE.md, Attribution).
public struct ModelUsageAttribution: Sendable, Equatable {
  public var purpose: ModelUsagePurpose
  /// The background job or step within the purpose, such as a memory job's kind.
  public var job: String?
  /// The assistant message a reply's requests belong to.
  public var reply: String?

  public init(purpose: ModelUsagePurpose, job: String? = nil, reply: String? = nil) {
    self.purpose = purpose
    self.job = job
    self.reply = reply
  }

  /// The attribution of the model requests the current task makes.
  @TaskLocal public static var current: ModelUsageAttribution?
}

/// Where the transport that sends one model request notes what only it
/// sees: the login that served it, the usage windows the provider answered
/// with, and the HTTP status of a refusal.
///
/// The harness binds a fresh receipt around each request
/// (``ModelCallReceipt/current``); the transport fills it in.
public actor ModelCallReceipt {
  /// What the transport noted.
  public struct Served: Sendable, Equatable {
    public var login: String?
    public var windows: [LoginUsageWindow]?
    public var httpStatus: Int?

    public init(login: String? = nil, windows: [LoginUsageWindow]? = nil, httpStatus: Int? = nil) {
      self.login = login
      self.windows = windows
      self.httpStatus = httpStatus
    }
  }

  public private(set) var served = Served()

  public init() {}

  /// Notes the login that answered and what it answered with; the last
  /// answer wins when the transport tried several logins.
  public func note(login: String?, windows: [LoginUsageWindow]?, httpStatus: Int) {
    served = Served(login: login, windows: windows ?? served.windows, httpStatus: httpStatus)
  }

  /// The receipt of the model request the current task is sending.
  @TaskLocal public static var current: ModelCallReceipt?
}

/// One model request as the harness saw it, for a recorder to price,
/// diagnose and store.
public struct ModelCallObservation: Sendable {
  /// How the request ended.
  public enum Ending: Sendable, Equatable {
    case completed
    case failed(String)
    case cancelled
  }

  public var request: AI.Request
  /// The usage the provider reported; nil when it reported none.
  public var usage: AI.Usage?
  public var round: Int
  public var attempt: Int
  /// When the request was sent.
  public var started: Date
  public var duration: Duration
  /// From sending to the first output, when it streamed.
  public var firstOutput: Duration?
  public var ending: Ending
  public var served: ModelCallReceipt.Served
  /// Whether the harness made it to summarize a transcript (compaction).
  public var compaction: Bool

  public init(
    request: AI.Request, usage: AI.Usage?, round: Int, attempt: Int, started: Date, duration: Duration,
    firstOutput: Duration? = nil, ending: Ending, served: ModelCallReceipt.Served, compaction: Bool = false
  ) {
    self.request = request
    self.usage = usage
    self.round = round
    self.attempt = attempt
    self.started = started
    self.duration = duration
    self.firstOutput = firstOutput
    self.ending = ending
    self.served = served
    self.compaction = compaction
  }
}

/// Stores what each model request cost and why. The harness calls it after
/// every request; it never throws, so recording never fails a reply.
public protocol ModelUsageRecording: Sendable {
  func record(_ observation: ModelCallObservation) async
}

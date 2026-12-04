/// One row of the `tunnel_calls` table: a tool call sent to a computer
/// (docs/DATA.md, Tunnel).
public struct TunnelCallRecord: Codable, Sendable, Equatable, Identifiable {
  /// The most output a call answers the model, in characters; a script
  /// shows what the next step needs, and long results (Cairn's) come in
  /// pages it asks for.
  public static let outputLimit = 15_000
  /// The most live output a running call keeps, in characters: its last
  /// ones (docs/DATA.md, Background jobs).
  public static let liveOutputLimit = 16_000

  public var owner: String
  public var call: String
  public var device: String
  public var conversation: String
  public var input: TunnelCallInput
  /// The Work folder's path the call runs in.
  public var folder: String
  public var state: TunnelCallState
  public var output: String?
  /// The HSR functions the script loaded with `HSR.loadTools`, as called;
  /// nil when it loaded none (PLUGIN_ARCHITECTURE.md, Tool discovery).
  public var loaded: [String]?
  /// The lists the script showed the person; nil when it showed none
  /// (PLUGIN_ARCHITECTURE.md, Showing results).
  public var shown: [ShownList]?
  /// Last monitor-output batch committed by the server, for retry deduplication.
  public var monitorSequence: Int64?
  public var created: Int64
  public var updated: Int64

  public var id: String { call }

  /// Whose request the call carries out; nil when the server did not
  /// establish it or wrote a value this build does not know.
  public var requester: TunnelCallRequester? { input.requester.flatMap(TunnelCallRequester.init(rawValue:)) }

  /// Whether the call runs a monitor script (docs/DATA.md, Monitor scripts).
  public var isMonitor: Bool { TunnelTool(rawValue: input.tool)?.isMonitor == true }

  /// Whether the call runs a script, and so can be a background job: a
  /// forwarded call (`host_call`) and a bash-mode command (`bash`) are not
  /// (docs/DATA.md, Background jobs; BASH_MODE.md).
  public var isScriptCall: Bool {
    input.tool != TunnelTool.hostCall.rawValue && input.tool != TunnelTool.bash.rawValue
      && input.tool != TunnelTool.modelRelay.rawValue
      && TunnelTool(rawValue: input.tool)?.reportsFailure != true
  }

  public init(
    owner: String, call: String, device: String, conversation: String, input: TunnelCallInput, folder: String,
    state: TunnelCallState = .queued, output: String? = nil, created: Int64, updated: Int64
  ) {
    self.owner = owner
    self.call = call
    self.device = device
    self.conversation = conversation
    self.input = input
    self.folder = folder
    self.state = state
    self.output = output
    self.created = created
    self.updated = updated
  }

  /// The call as a query answers it: its lists without their buttons' calls.
  public var withoutRequests: TunnelCallRecord {
    var record = self
    record.shown = shown?.map(\.withoutRequests)
    return record
  }

  /// `text` cut to `limit` characters: its start and its end, which
  /// hold the call's first output and its result or error, and a line
  /// saying how much was left out.
  public static func clipped(_ text: String, limit: Int = outputLimit) -> String {
    guard text.count > limit else { return text }
    let kept = limit / 2
    let cut = text.count - 2 * kept
    return String(text.prefix(kept))
      + "\n[… \(cut) characters cut: show less, or ask for the next page …]\n"
      + String(text.suffix(kept))
  }
}

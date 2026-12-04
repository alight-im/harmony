import Foundation
import HarmonyHSR
import HarmonyPluginWire

/// Runs this App's own HSR plugin on one of the account's machines from its
/// UI (PLUGIN_ARCHITECTURE.md, From an App's UI: a control plane).
///
/// A UI never waits: ``call(_:request:on:)`` sends the call and answers its
/// id; the answer arrives later and the UI updates, when
/// ``answer(_:as:)`` gives the result or throws the error.
@MainActor
public enum HarmonyApp {
  private static var appID = ""
  /// Each call's answer as it arrived, by call id.
  private static var answers: [String: Result<Data, HSRPluginCallError>] = [:]

  static func setAppID(_ id: String) { appID = id }

  /// Sends `operation` of this App's HSR plugin, with `request`, to
  /// `machine` (a ``PluginMachine/machine``), and answers the call's id.
  @discardableResult
  public static func call<Request: Encodable>(_ operation: String, request: Request, on machine: String) throws
    -> String
  {
    guard !appID.isEmpty else { throw HSRPluginCallError.appContextMissing }
    let bytes = try HSRRemoteCall.request(
      plugin: appID, operation: operation, payload: try HSRWire.encode(request), appID: appID)
    let call = UUID().uuidString.lowercased()
    HarmonyOutbox.post(.callOnMachine(call: call, machine: machine, request: bytes))
    return call
  }

  /// The answer to `call`: nil while it runs, its result once the machine
  /// answered.
  ///
  /// - Throws: The plugin's error, or why the machine gave no answer.
  public static func answer<Response: Decodable>(_ call: String, as response: Response.Type = Response.self) throws
    -> Response?
  {
    guard let answer = answers[call] else { return nil }
    return try HSRWire.decode(Response.self, from: try answer.get())
  }

  /// Forgets `call`'s answer once the UI has used it.
  public static func forget(_ call: String) { answers.removeValue(forKey: call) }

  static func receive(call: String, answer: Data?, error: String?) {
    if let error { answers[call] = .failure(.answeredWithError(error)); return }
    guard let answer else { answers[call] = .failure(.emptyResponse); return }
    do {
      answers[call] = .success(try HSRRemoteCall.payload(of: answer))
    } catch let failure as HSRPluginCallError {
      answers[call] = .failure(failure)
    } catch {
      answers[call] = .failure(.answeredWithError("\(error)"))
    }
  }
}

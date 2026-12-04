import Foundation
import Kten

/// One action addressed to a particular running browser instance. Session IDs expire on restart.
public struct BrowserRequest: Codable, Equatable, Identifiable, Sendable {
  /// One-shot request identity.
  public let id: String
  /// Window selected by the user or agent.
  public let window: String
  /// Conversation requesting the action, absent for an interactive CLI.
  public let conversation: String?
  /// Command and positional arguments.
  public let arguments: [String]
  /// Local expiry prevents disconnected clients from replaying old instructions.
  public let expires: Int64

  /// Builds a bounded request to an already open browser.
  public init(window: String, conversation: String?, arguments: [String], now: Int64) throws {
    guard UUID(uuidString: window) != nil, !arguments.isEmpty, arguments.count <= 8,
          arguments.allSatisfy({ $0.utf8.count <= 65_536 }), now > 0, now < Int64.max - 120_000
    else { throw BrowserFailure.unboundedCommand }
    self.id = UUID().uuidString.lowercased()
    self.window = window
    self.conversation = conversation
    self.arguments = arguments
    self.expires = now + 120_000
  }

  /// The system sign-in surface requires interaction even in a full-access window.
  public func needsApproval(fullAccess: Bool) -> Bool {
    !fullAccess || arguments.first == "signin"
  }

  /// Window-specific inbox for the current launch.
  public static func inbox(_ window: String) -> String { "browser-request-" + window }

  /// A private response namespace for this call.
  public var reply: String { "browser-answer-" + id }

  /// Decodes a request and verifies that the address and lifetime match the receiving window.
  public static func read(_ row: AppDataRecord, window: String, now: Int64) throws -> Self {
    let request = try KtenDecoder().decode(Self.self, from: row.value)
    guard request.window == window, row.app == inbox(window), request.id == row.dataKey,
      UUID(uuidString: request.id) != nil, now > 0, request.expires > now, request.expires - now <= 120_000,
      !request.arguments.isEmpty, request.arguments.count <= 8,
      request.arguments.allSatisfy({ $0.utf8.count <= 65_536 })
    else { throw BrowserFailure.expiredOrMisdirected }
    return request
  }

  /// Encodes this call as a short-lived Kten message over account sync.
  public func message(at time: Int64) throws -> AppDataSave {
    AppDataSave(app: Self.inbox(window), key: id, value: try KtenEncoder().encode(self), at: time)
  }

  /// Packages the result for the caller. A refusal is distinct from page content.
  public func answer(_ result: Result<String, BrowserFailure>, at time: Int64) throws -> AppDataSave {
    let response: Response
    switch result {
    case .success(let value): response = .success(String(value.prefix(64_000)))
    case .failure(let failure): response = .failure(failure.message)
    }
    return AppDataSave(app: reply, key: id, value: try KtenEncoder().encode(response), at: time)
  }

  /// Returns a successful answer or propagates a refusal.
  public func result(_ row: AppDataRecord) throws -> String {
    guard row.app == reply, row.dataKey == id else { throw BrowserFailure.unexpectedResponse }
    switch try KtenDecoder().decode(Response.self, from: row.value) {
    case .success(let value): return value
    case .failure(let message): throw BrowserFailure.answeredByBrowser(message)
    }
  }

  private enum Response: Codable { case success(String), failure(String) }
}

/// A rejected or unsuccessful browser action.
public enum BrowserFailure: LocalizedError, Sendable, Equatable {
  case unboundedCommand
  case expiredOrMisdirected
  case unexpectedResponse
  case noAnswerInTime
  /// What the running browser answered; only its text crosses account sync.
  case answeredByBrowser(String)
  case approvalRefused
  case signInTargetChanged
  case signInPageScript
  case missingCommand
  case unknownCommand
  case noSpaceChosen
  case noProfileName
  case noSpaceName
  case noFolderName
  case noProfileChosen
  case noDirectionChosen
  case folderOutsideSpace
  case tabOutsideSpace
  case noAddressOrSearch
  case noWebAddress
  case noRetentionHours
  case archivedTabGone
  case notAWebPage
  case pageStillLoading
  /// The page's own script error, for the agent that wrote the script.
  case pageScriptFailed(String)
  case actionFailed

  /// Reason shown to the caller.
  public var message: String {
    switch self {
    case .unboundedCommand: "A browser window ID and a bounded command are required."
    case .expiredOrMisdirected: "Expired or misdirected browser request."
    case .unexpectedResponse: "Unexpected browser response."
    case .noAnswerInTime: "The browser did not respond before the request expired."
    case .answeredByBrowser(let message): message
    case .approvalRefused: "Request denied, expired or changed during review."
    case .signInTargetChanged: "Sign-in target changed."
    case .signInPageScript: "Sign-in pages cannot run agent scripts."
    case .missingCommand: "Missing command."
    case .unknownCommand: "Unknown browser command."
    case .noSpaceChosen: "Choose a browser space first."
    case .noProfileName: "Give a profile name."
    case .noSpaceName: "Give a space name."
    case .noFolderName: "Give a folder name."
    case .noProfileChosen: "Choose a profile."
    case .noDirectionChosen: "Choose left or right."
    case .folderOutsideSpace: "Choose a folder in this space."
    case .tabOutsideSpace: "Choose a tab in the current space."
    case .noAddressOrSearch: "Give a web address or a search."
    case .noWebAddress: "Give a web address."
    case .noRetentionHours: "Give the inactivity hours or zero to disable."
    case .archivedTabGone: "Archived tab unavailable."
    case .notAWebPage: "Select a web page."
    case .pageStillLoading: "The target page must finish loading before evaluation."
    case .pageScriptFailed(let exception): "The script failed in the page: \(exception)"
    case .actionFailed: "The browser could not finish the action. Check the page, then try again."
    }
  }
  /// Description propagated through the CLI and HSR.
  public var errorDescription: String? { message }
}

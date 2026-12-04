import AlightAccountOutsiderFramework
import Foundation
import Kten

/// The delegated Alight identity an ACS sandbox carries, as it reaches the
/// sandbox in `ACS_SANDBOX_IDENTITY` (Infrastructure: Sandbox, Identity
/// inside a sandbox): base64url without padding of this Kten value.
///
/// It is stored only through Alight Account's library, which puts it in
/// `~/.alight` where every Alight tool in the sandbox (Cairn, the Harmony
/// Tunnel) looks; nothing here prints or logs it.
public struct SandboxIdentityGrant: Codable, Sendable, Equatable {
  /// The environment variable the sandbox carries it in.
  public static let variable = "ACS_SANDBOX_IDENTITY"

  public var origin: String
  public var client: String
  public var device: String
  public var accessToken: String
  public var expiresIn: Int
  public var refreshToken: String?
  public var session: String

  public init(
    origin: String, client: String, device: String, accessToken: String, expiresIn: Int, refreshToken: String?,
    session: String
  ) {
    self.origin = origin
    self.client = client
    self.device = device
    self.accessToken = accessToken
    self.expiresIn = expiresIn
    self.refreshToken = refreshToken
    self.session = session
  }

  /// The grant in `environment`, or nil when the process is not in a sandbox
  /// with an identity.
  ///
  /// - Throws: When the variable is set but does not decode.
  public static func from(_ environment: [String: String]) throws -> SandboxIdentityGrant? {
    guard let text = environment[variable], !text.isEmpty else { return nil }
    var base64 = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
    base64 += String(repeating: "=", count: (4 - base64.count % 4) % 4)
    guard let data = Data(base64Encoded: base64) else { throw CloudIdentityFailure.undecodable }
    do {
      return try KtenDecoder().decode(SandboxIdentityGrant.self, from: data)
    } catch {
      throw CloudIdentityFailure.unreadable("\(error)")
    }
  }

  /// The grant as Alight Account answers a sign-in.
  public var answer: AlightTokenAnswer {
    AlightTokenAnswer(accessToken: accessToken, expiresIn: expiresIn, refreshToken: refreshToken, session: session)
  }
}

/// Where adopted identities go: Alight Account's sign-ins of this process.
public protocol SandboxIdentityStore: Sendable {
  /// The accounts already signed in here.
  func accounts() throws -> [String]
  /// Stores a finished sign-in and answers its account.
  func add(_ answer: AlightTokenAnswer, origin: String, client: String, device: String) async throws -> String
}

/// Signs this sandbox in with the identity it was made with.
public enum SandboxIdentityAdoption {
  /// Stores the sandbox's identity once: when `environment` carries one and
  /// no account is signed in here yet. Its refresh token rotates from then
  /// on in `~/.alight`, so the copy in the environment is never used again.
  /// Answers the account adopted, nil when nothing changed.
  public static func adopt(from environment: [String: String], into store: some SandboxIdentityStore) async throws -> String? {
    guard let grant = try SandboxIdentityGrant.from(environment), try store.accounts().isEmpty else { return nil }
    return try await store.add(grant.answer, origin: grant.origin, client: grant.client, device: grant.device)
  }
}

/// Why a sandbox's identity could not be read.
public enum CloudIdentityFailure: Error, CustomStringConvertible {
  case undecodable
  case unreadable(String)

  public var description: String {
    switch self {
    case .undecodable: "\(SandboxIdentityGrant.variable) is not base64url"
    case .unreadable(let reason): "\(SandboxIdentityGrant.variable) does not read as an identity: \(reason)"
    }
  }
}

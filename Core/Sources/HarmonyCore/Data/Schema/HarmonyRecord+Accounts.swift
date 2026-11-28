import KwiftDB

extension AccountRecord: HarmonyRecord {
  public struct Key: HarmonyKey {
    public typealias Record = AccountRecord
    public var owner: String
    public init(owner: String) { self.owner = owner }
    public var values: [Value] { [.text(owner)] }
  }
  public static var table: HarmonyTable { .accounts }
  public var key: Key { Key(owner: owner) }
}

extension AccountIdentityRecord: HarmonyRecord {
  public struct Key: HarmonyKey {
    public typealias Record = AccountIdentityRecord
    public var issuer: String
    public var subject: String
    public init(issuer: String, subject: String) {
      self.issuer = issuer
      self.subject = subject
    }
    public var values: [Value] { [.text(issuer), .text(subject)] }
  }
  public static var table: HarmonyTable { .accountIdentities }
  public var key: Key { Key(issuer: issuer, subject: subject) }
}

extension PlanRecord: HarmonyRecord {
  public struct Key: HarmonyKey {
    public typealias Record = PlanRecord
    public var plan: String
    public init(plan: String) { self.plan = plan }
    public var values: [Value] { [.text(plan)] }
  }
  public static var table: HarmonyTable { .plans }
  public var key: Key { Key(plan: plan) }
}

extension ModelLoginRecord: HarmonyRecord {
  public struct Key: HarmonyKey {
    public typealias Record = ModelLoginRecord
    public var owner: String
    public var login: String
    public init(owner: String, login: String) {
      self.owner = owner
      self.login = login
    }
    public var values: [Value] { [.text(owner), .text(login)] }
  }
  public static var table: HarmonyTable { .modelLogins }
  public var key: Key { Key(owner: owner, login: login) }
}

extension ModelLoginRequestRecord: HarmonyRecord {
  public struct Key: HarmonyKey {
    public typealias Record = ModelLoginRequestRecord
    public var owner: String
    public var request: String
    public init(owner: String, request: String) {
      self.owner = owner
      self.request = request
    }
    public var values: [Value] { [.text(owner), .text(request)] }
  }
  public static var table: HarmonyTable { .modelLoginRequests }
  public var key: Key { Key(owner: owner, request: request) }
}

extension DefaultModelRecord: HarmonyRecord {
  public struct Key: HarmonyKey {
    public typealias Record = DefaultModelRecord
    public var scope: String
    public init(scope: String) { self.scope = scope }
    public var values: [Value] { [.text(scope)] }
  }
  public static var table: HarmonyTable { .defaultModels }
  public var key: Key { Key(scope: scope) }
}

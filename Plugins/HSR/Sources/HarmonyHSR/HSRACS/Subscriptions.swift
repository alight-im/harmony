extension HSRACS {
  /// Read the dedicated Mail eligibility account on this control plane.
  public static func mailStatus(region: String? = nil, on machine: String? = nil) throws -> HSRACSMailRegistration {
    try call("mail.status", HSRACSRequest(region: region), on: machine)
  }

  /// Bind Mail to a dedicated ACS service account. Supply the previous ID to replace a binding.
  public static func bindMailService(
    _ account: String, replacing previous: String? = nil, region: String? = nil, on machine: String? = nil
  ) throws -> HSRACSMailRegistration {
    try call("mail.bindService", HSRACSRequest(region: region, id: account, previousMailAccount: previous), on: machine)
  }

  /// Record a confirmed subscription period without charging a payment method.
  /// Supply the personal subject and future UTC expiry as YYYY-MM-DDTHH:MM:SSZ.
  public static func grantSubscription(
    _ plan: HSRACSSubscriptionPlan, to subject: String, expires: String,
    region: String? = nil, on machine: String? = nil
  ) throws -> HSRACSSubscriptionChange {
    try call(
      "subscriptions.grant",
      HSRACSRequest(region: region, id: subject, subscriptionPlan: plan, subscriptionExpiry: expires),
      on: machine)
  }

  /// Revoke one plan for a personal subject, preserving every other plan.
  public static func revokeSubscription(
    _ plan: HSRACSSubscriptionPlan, from subject: String, region: String? = nil, on machine: String? = nil
  ) throws -> HSRACSSubscriptionChange {
    try call("subscriptions.revoke", HSRACSRequest(region: region, id: subject, subscriptionPlan: plan), on: machine)
  }
}

/// The dedicated Mail reader, without any service credentials.
public struct HSRACSMailRegistration: Codable, Equatable, Sendable {
  /// The bound service account, or nil if no account has been assigned.
  public let account: String?

  /// The registration confirmed by ACS.
  public init(account: String?) { self.account = account }
}

/// Personal plans that include Mail.
public enum HSRACSSubscriptionPlan: String, Codable, Sendable {
  case cloud, one, mail
}

/// Confirmation returned only after ACS acknowledged a grant or revocation.
public struct HSRACSSubscriptionChange: Codable, Equatable, Sendable {
  /// The subscriber's personal subject.
  public let subject: String
  /// The affected plan.
  public let plan: HSRACSSubscriptionPlan
  /// The new UTC expiry, or nil after revocation.
  public let expires: String?

  /// Builds a summary of one confirmed change.
  public init(subject: String, plan: HSRACSSubscriptionPlan, expires: String?) {
    self.subject = subject
    self.plan = plan
    self.expires = expires
  }
}

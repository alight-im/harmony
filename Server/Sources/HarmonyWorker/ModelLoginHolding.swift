import HarmonyCore

/// The computer a model request goes through, and the logins it may use
/// there: a login is held by exactly one computer and used only on it
/// (docs/DATA.md, Model logins; Model requests through the tunnel).
public enum ModelLoginComputer: Sendable, Equatable {
  /// The account's Cloud; `device` is its tunnel device, nil before the
  /// Cloud first registered.
  case cloud(device: String?)
  /// One of the account's other computers.
  case device(String, name: String)

  /// The computer a conversation works on: its `device`, else Cloud. A
  /// machine that is no longer set up stays the conversation's computer and
  /// holds nothing; it never falls back to another one.
  public static func of(
    _ conversation: ConversationRecord, devices: [TunnelDeviceRecord]
  ) -> ModelLoginComputer {
    let cloud = ModelLoginComputer.cloud(device: devices.first(where: \.isCloud)?.device)
    guard let id = conversation.device else { return cloud }
    guard let device = devices.first(where: { $0.device == id }) else {
      return .device(id, name: "the conversation's computer, which is no longer set up")
    }
    return device.isCloud ? cloud : .device(device.device, name: device.name)
  }

  /// The tunnel device id, when there is one.
  public var deviceID: String? {
    switch self {
    case .cloud(let device): device
    case .device(let device, _): device
    }
  }

  /// The computer's name as people see it.
  public var name: String {
    switch self {
    case .cloud: "Cloud"
    case .device(_, let name): name
    }
  }
}

/// Which logins a request may use on its computer.
public enum ModelLoginHolding {
  /// The logins `computer` holds, in the order given: those naming its
  /// device as holder, plus, on a computer other than Cloud, logins linked
  /// before holders (no holder), which that computer then takes. Cloud never
  /// takes a login: it signs in itself. With no computer (an account's own
  /// job, such as memory) every login qualifies, each used on its holder.
  public static func eligible(_ logins: [ModelLoginRecord], on computer: ModelLoginComputer?) -> [ModelLoginRecord] {
    switch computer {
    case nil: logins
    case .cloud(let device): device.map { cloud in logins.filter { $0.holder == cloud } } ?? []
    case .device(let device, _): logins.filter { $0.holder == device || $0.holder == nil }
    }
  }

  /// `login` as it is saved once `computer` used it: a login with no holder
  /// is taken by the computer other than Cloud that used it first; nil when
  /// nothing changes.
  public static func taken(_ login: ModelLoginRecord, by computer: ModelLoginComputer?) -> ModelLoginRecord? {
    guard login.holder == nil, case .device(let device, _) = computer else { return nil }
    var taken = login
    taken.holder = device
    return taken
  }

  /// What a reply says when `computer` holds no login of `provider`, and how
  /// to sign in there.
  public static func noLogin(_ provider: ModelLoginProvider, on computer: ModelLoginComputer) -> String {
    switch computer {
    case .cloud:
      "Cloud holds no \(provider.title) login. Sign in to \(provider.title) in Cloud: in Settings > Model logins, "
        + "add a \(provider.title) login for Cloud, or run `harmony logins add \(provider.rawValue) --computer cloud`. "
        + "A login belongs to the computer that signed in, so a login on another computer does not serve Cloud."
    case .device(_, let name):
      "\(name) holds no \(provider.title) login. Sign in to \(provider.title) on \(name): in Settings > Model logins, "
        + "add a \(provider.title) login for \(name), or run "
        + "`harmony logins add \(provider.rawValue) --computer \"\(name)\"`."
    }
  }
}

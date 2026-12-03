import ModelBoard

/// Which catalog models a login serves, from the ids its provider listed for
/// it (docs/DATA.md, Model logins, served models).
public enum ServedModels {
  /// A model's raw id, built from its identity: `family-version`, then
  /// `-variant` when it has one, lowercase (GLM-5.3 Flash: `glm-5.3-flash`).
  public static func rawID(of model: Model) -> String {
    var parts = [model.identity.family.rawValue, model.identity.version]
    if let variant = model.identity.variant { parts.append(variant.rawValue) }
    return parts.joined(separator: "-").lowercased()
  }

  /// The id a login uses for `model` on `service`, or nil when it does not
  /// serve it.
  ///
  /// 1. When the model has a remote id for the service, the login serves it
  ///    when that id is listed.
  /// 2. Otherwise the login serves it when a listed id equals the model's raw
  ///    id once any vendor prefix before the last `/` is dropped; the listed
  ///    id is the one to use.
  /// 3. Otherwise it does not serve it.
  ///
  /// - Parameter served: The ids the login's provider listed; nil when the
  ///   login was never listed, which trusts the catalog's own remote id.
  public static func id(of model: Model, on service: Service, served: [String]?) -> String? {
    if let remote = model.remoteIDs.first(where: { $0.service == service }) {
      guard let served else { return remote.id }
      return served.contains(remote.id) ? remote.id : nil
    }
    guard let served else { return nil }
    let raw = rawID(of: model)
    return served.first { listed in
      let name = listed.split(separator: "/").last.map(String.init) ?? listed
      return name.lowercased() == raw
    }
  }

  /// The id any of `logins` uses for `model` on `service`, or nil when none
  /// serves it. A login listed earlier in `logins` wins.
  public static func id(of model: Model, on service: Service, logins: [ModelLoginRecord]) -> String? {
    for login in logins {
      if let id = id(of: model, on: service, served: login.served) { return id }
    }
    return nil
  }

  /// Whether `login` serves the model a request names by `id` on its
  /// provider's service: a login never listed serves anything the catalog
  /// routes there.
  public static func serves(_ login: ModelLoginRecord, id: String) -> Bool {
    guard let served = login.served else { return true }
    return served.contains(id)
  }
}

extension ModelLoginProvider {
  /// The catalog service this login's models go through: the inverse of
  /// ``init(catalogProvider:)``.
  public var service: Service {
    switch self {
    case .claude: .anthropic
    case .openai: .openAI
    case .nvidiaNIM: .nvidiaNIM
    case .openRouter: .openRouter
    case .devin: .devin
    }
  }
}

/// One row of `app_functions`: one function of one published version of an
/// App (PLUGIN_ARCHITECTURE.md, The Apps page; docs/DATA.md). Server-side:
/// devices read a group's functions a page at a time through
/// `harmony-app-functions`, never the whole list with the App's details.
public struct AppFunctionRecord: Codable, Sendable, Equatable {
  public var app: String
  public var version: String
  /// The function, as a script calls it: `EC2.describeInstances`.
  public var function: String
  /// The group it belongs to, by the name it loads with (`HSRAWS.EC2`);
  /// empty for an ungrouped function.
  public var group: String
  public var header: String
  public var description: String
  /// `read` or `write`.
  public var access: String
  /// Its place in the App's list, which pages follow.
  public var order: Int64

  public init(
    app: String, version: String, function: String, group: String, header: String, description: String,
    access: String, order: Int64
  ) {
    self.app = app
    self.version = version
    self.function = function
    self.group = group
    self.header = header
    self.description = description
    self.access = access
    self.order = order
  }

  /// The row of `function`, the `order`th of `version` of `app`.
  public init(app: String, version: String, function: AppDetails.Function, order: Int) {
    self.init(
      app: app, version: version, function: function.name, group: function.group ?? "", header: function.header,
      description: function.description, access: function.access, order: Int64(order))
  }

  /// The function as the App pages show it.
  public var details: AppDetails.Function {
    AppDetails.Function(
      name: function, header: header, description: description, access: access, group: group.isEmpty ? nil : group)
  }
}

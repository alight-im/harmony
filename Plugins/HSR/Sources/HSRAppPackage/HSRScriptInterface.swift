/// An App's script interface: what a Work script can call through the App's
/// script module, as data (PLUGIN_ARCHITECTURE.md, Script interfaces).
///
/// It declares functions and the data types they take and answer, never
/// code: each function names the plugin operation it calls and the request
/// it sends, and Harmony writes the module scripts compile against from it
/// on each computer. `hsr-package` extracts it from the App's declared
/// script API when the App is packaged; publishers write nothing else.
public struct HSRScriptInterface: Codable, Sendable, Equatable {
  /// The format this version of Harmony writes and reads.
  public static let currentFormat = 1

  /// The interface's format version, ``currentFormat``.
  public var format: Int
  /// The script module scripts import for the App's ungrouped functions,
  /// such as `HSRCairn`. A group's functions live in a module of their own,
  /// ``Group/module(in:)``.
  public var module: String
  /// The App's named groups of functions, for an App with too many to list
  /// (AWS: one per service); empty for an App whose functions are all listed.
  public var groups: [Group]
  public var functions: [Function]
  public var types: [DataType]

  public init(format: Int = Self.currentFormat, module: String, groups: [Group] = [], functions: [Function], types: [DataType] = []) {
    self.format = format
    self.module = module
    self.groups = groups
    self.functions = functions
    self.types = types
  }

  /// A named group of functions: listed to the model as one line, searched
  /// and loaded as one unit, and compiled as its own module.
  public struct Group: Codable, Sendable, Equatable {
    /// Its Swift namespace and name, such as `EC2`; scripts call its
    /// functions as `EC2.describeInstances`.
    public var name: String
    /// One line saying what it holds.
    public var summary: String

    public init(name: String, summary: String) {
      self.name = name
      self.summary = summary
    }

    /// The module its functions are compiled into: the App's module and its
    /// name, `HSRAWSEC2`.
    public func module(in interface: HSRScriptInterface) -> String { interface.module + name }

    /// The name a script loads and searches it by: `HSRAWS.EC2`.
    public func qualifiedName(in interface: HSRScriptInterface) -> String { interface.module + "." + name }
  }

  /// One function a script calls.
  public struct Function: Codable, Sendable, Equatable {
    /// The namespace it is declared in, such as `HSRCairn` or `EC2`.
    public var namespace: String
    /// Its own name: `push`.
    public var name: String
    /// The group it belongs to; nil for an ungrouped function.
    public var group: String?
    public var parameters: [Parameter]
    /// The type it answers; nil when it answers nothing.
    public var returns: String?
    public var isAsync: Bool
    /// What it does, from its doc comment: what the model reads.
    public var description: String
    /// The App whose plugin answers it: the package's id.
    public var plugin: String
    /// The plugin operation it calls.
    public var operation: String
    /// The request it sends, a Swift expression over its parameters
    /// (`HSRPackageRequest(package: workspace, page: page)`); see
    /// ``HSRScriptInterfaceRules``.
    public var request: String
    /// The parameter naming the machine the call runs on (`machine`, for
    /// `on machine: String? = nil`); nil when it has none.
    public var machine: String?

    public init(
      namespace: String, name: String, group: String? = nil, parameters: [Parameter], returns: String?,
      isAsync: Bool = false, description: String, plugin: String, operation: String, request: String,
      machine: String? = nil
    ) {
      self.namespace = namespace
      self.name = name
      self.group = group
      self.parameters = parameters
      self.returns = returns
      self.isAsync = isAsync
      self.description = description
      self.plugin = plugin
      self.operation = operation
      self.request = request
      self.machine = machine
    }

    /// The name a script calls it by: `HSRCairn.push`.
    public var qualifiedName: String { namespace + "." + name }

    /// Its Swift declaration without `public` or the `on:` machine, which
    /// the Work prompt states once: the header the model reads.
    public var header: String {
      let shown = parameters.filter { $0.name != machine }
      var text = "static func \(name)(\(shown.map(\.declaration).joined(separator: ", ")))"
      text += isAsync ? " async throws" : " throws"
      if let returns { text += " -> \(returns)" }
      return text
    }
  }

  /// One parameter of a function.
  public struct Parameter: Codable, Sendable, Equatable {
    /// Its argument label: `_` for none, nil when it is the name itself.
    public var label: String?
    /// The name the request expression refers to it by.
    public var name: String
    public var type: String
    /// Its default value as written (`1`, `nil`, `[]`, `.debug`).
    public var defaultValue: String?

    public init(label: String? = nil, name: String, type: String, defaultValue: String? = nil) {
      self.label = label
      self.name = name
      self.type = type
      self.defaultValue = defaultValue
    }

    /// `onto changeset: String? = nil`.
    public var declaration: String {
      var text = label.map { "\($0) \(name)" } ?? name
      text += ": \(type)"
      if let defaultValue { text += " = \(defaultValue)" }
      return text
    }
  }

  /// One data type functions take or answer: its stored fields or cases,
  /// never code. Harmony gives a structure a memberwise initializer, and a
  /// request an empty initializer and one modifier per field.
  public struct DataType: Codable, Sendable, Equatable {
    /// Its name, qualified by the namespace it is nested in:
    /// `HSRHarmonyServer.Target`.
    public var name: String
    /// The group it belongs to; nil for the App's module.
    public var group: String?
    public var description: String
    public var kind: Kind
    /// The protocols it conforms to beyond `Codable` and `Sendable`, among
    /// ``HSRScriptInterfaceRules/conformances``.
    public var conformances: [String]

    public init(name: String, group: String? = nil, description: String = "", kind: Kind, conformances: [String] = []) {
      self.name = name
      self.group = group
      self.description = description
      self.kind = kind
      self.conformances = conformances
    }

    /// What a data type holds.
    public enum Kind: Codable, Sendable, Equatable {
      /// Stored fields, in order.
      case structure([Field])
      /// A closed enumeration with raw values of `rawType` (`String`, `Int`).
      case enumeration(rawType: String, cases: [Case])
      /// An open set of strings (`rawValue`), with the values it knows as
      /// static constants: a value outside them still decodes.
      case stringValue([Case])
      /// Exactly one of several values, each under its own key.
      case union([Field])
      /// The options of one call (PLUGIN_ARCHITECTURE.md, Order-free
      /// calls): stored fields that all have defaults, set in any order.
      /// Harmony gives it `init()` and, per field, a modifier answering a
      /// changed copy (`Build().product("x").sdk("y")`), never a memberwise
      /// initializer, whose labels would have to come in order.
      case request([Field])
    }
  }

  /// One stored field of a structure or request, or one case of a union.
  public struct Field: Codable, Sendable, Equatable {
    public var name: String
    /// Its type; optional fields end in `?`.
    public var type: String
    /// The key it is encoded under, when it is not ``name``.
    public var key: String?
    /// The memberwise initializer's default value for it; a request
    /// field's initial value; a union case's default associated value
    /// (`.swiftly()` for `case swiftly(String = "")`).
    public var defaultValue: String?
    /// Whether it is stored boxed, for a type that contains itself.
    public var isIndirect: Bool
    public var description: String

    public init(
      name: String, type: String, key: String? = nil, defaultValue: String? = nil, isIndirect: Bool = false,
      description: String = ""
    ) {
      self.name = name
      self.type = type
      self.key = key
      self.defaultValue = defaultValue
      self.isIndirect = isIndirect
      self.description = description
    }
  }

  /// One case of an enumeration or a string value.
  public struct Case: Codable, Sendable, Equatable {
    public var name: String
    /// Its raw value as a Swift literal: `"server"`, `3`.
    public var rawValue: String
    public var description: String

    public init(name: String, rawValue: String, description: String = "") {
      self.name = name
      self.rawValue = rawValue
      self.description = description
    }
  }

  /// The functions of `group` (nil: the ungrouped ones).
  public func functions(in group: String?) -> [Function] {
    functions.filter { $0.group == group }
  }

  /// The group a script loads by `name` (`HSRAWS.EC2`).
  public func group(named name: String) -> Group? {
    groups.first { $0.qualifiedName(in: self) == name }
  }

  /// Every module scripts can import from this interface, with the group
  /// each one holds (nil: the App's own module).
  public var modules: [(name: String, group: String?)] {
    [(module, nil)] + groups.map { ($0.module(in: self), $0.name) }
  }
}

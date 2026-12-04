@testable import HSRAppPackage
import Testing

@Suite struct ScriptInterfaceTypeDeclarationTests {
  typealias Interface = HSRScriptInterface

  static let interface = Interface(
    module: "HSRAWS",
    groups: [Interface.Group(name: "Lightsail", summary: "Lightsail")],
    functions: [
      Interface.Function(
        namespace: "Lightsail", name: "getInstances", group: "Lightsail", parameters: [],
        returns: "[Instance]", isAsync: false, description: "Every instance.", plugin: "aws",
        operation: "lightsail.get-instances", request: "[String: String]()")
    ],
    types: [
      Interface.DataType(
        name: "Lightsail.Instance", group: "Lightsail",
        kind: .structure([
          Interface.Field(name: "publicIpAddress", type: "String?"),
          Interface.Field(name: "state", type: "InstanceState?"),
        ])),
      Interface.DataType(
        name: "Lightsail.InstanceState", group: "Lightsail",
        kind: .structure([Interface.Field(name: "name", type: "String?")])),
      Interface.DataType(name: "Lightsail.Unrelated", group: "Lightsail", kind: .structure([])),
    ])

  @Test func aFunctionsTypesAndTheirFieldsTypesAreDeclared() throws {
    let declarations = Self.interface.typeDeclarations(for: Self.interface.functions[0])
    #expect(declarations.count == 2)
    #expect(declarations[0].contains("struct Lightsail.Instance"))
    #expect(declarations[0].contains("var publicIpAddress: String?"))
    #expect(declarations[1].contains("struct Lightsail.InstanceState"))
    #expect(!declarations.joined().contains("Unrelated"))
  }

  @Test func aTypeOfTheSameNameInAnotherGroupIsNotShown() throws {
    var interface = Self.interface
    interface.types.insert(
      Interface.DataType(
        name: "AutoScaling.Instance", group: "AutoScaling",
        kind: .structure([Interface.Field(name: "healthStatus", type: "String?")])), at: 0)
    let declarations = interface.typeDeclarations(for: interface.functions[0])
    #expect(declarations[0].contains("struct Lightsail.Instance"))
    #expect(!declarations.joined().contains("AutoScaling"))
  }

  @Test func aLongListOfKnownValuesIsCutShort() {
    let cases = (0..<1_000).map { Interface.Case(name: "t\($0)", rawValue: "\"t\($0)\"") }
    let declaration = Interface.declaration(
      of: Interface.DataType(name: "EC2.InstanceType", group: "EC2", kind: .stringValue(cases)))
    #expect(declaration.split(separator: "\n").count == Interface.knownValuesShown + 3)
    #expect(declaration.contains("… and 976 more"))
  }
}

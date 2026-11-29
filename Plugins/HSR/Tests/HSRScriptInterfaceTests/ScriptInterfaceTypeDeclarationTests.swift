import HSRAppPackage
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
}

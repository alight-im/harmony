import Foundation
import HSRAppPackage
import SwiftParser
import SwiftSyntax

/// A project function compiled with the calling Work script. The host can
/// enumerate its signature without running a project build or any Swift code.
package struct ProjectScriptExtension: Sendable {
  package let module: String
  package let name: String
  package let declaration: String
  package let header: String
  package let documentation: String

  /// Accept only plain Swift extensions containing named static functions.
  /// Reconstruct those declarations from the syntax tree so imports and
  /// top-level project statements never enter the script.
  package static func parse(_ source: String, file: String) throws -> [Self] {
    let tree = Parser.parse(source: source)
    func invalid(_ reason: String) -> ProjectExtensionError {
      ProjectExtensionError(file: file, reason: reason)
    }
    guard !tree.hasError else { throw invalid("Correct the Swift syntax.") }
    var functions = [Self]()
    var imports = Set<String>()
    for statement in tree.statements {
      if let item = statement.item.as(ImportDeclSyntax.self), item.attributes.isEmpty,
        item.modifiers.isEmpty, item.importKindSpecifier == nil, item.path.count == 1
      {
        imports.insert(item.path.trimmedDescription)
        continue
      }
      guard let block = statement.item.as(ExtensionDeclSyntax.self),
        let type = block.extendedType.as(IdentifierTypeSyntax.self), type.genericArgumentClause == nil,
        block.attributes.isEmpty, block.modifiers.allSatisfy({ $0.name.text == "public" }),
        block.inheritanceClause == nil, block.genericWhereClause == nil,
        HSRScriptInterfaceRules.isIdentifier(type.name.text)
      else { throw invalid("Use a plain extension of an installed App module.") }
      let module = type.name.text
      for member in block.memberBlock.members {
        guard let function = member.decl.as(FunctionDeclSyntax.self),
          function.attributes.isEmpty, function.body != nil, function.genericParameterClause == nil,
          function.genericWhereClause == nil, HSRScriptInterfaceRules.isIdentifier(function.name.text),
          !function.name.text.hasPrefix("`"),
          ScriptDeclarationCollector.isStatic(function.modifiers),
          function.modifiers.allSatisfy({ ["public", "static"].contains($0.name.text) }),
          !function.tokens(viewMode: .sourceAccurate).contains(where: { $0.text.hasPrefix("#") || $0.text == "@" })
        else { throw invalid("Declare named static functions with bodies and no compiler directives.") }
        let name = function.name.text
        for parameter in function.signature.parameterClause.parameters {
          if let value = parameter.defaultValue, !HSRScriptInterfaceRules.isExpression(value.value.trimmedDescription) {
            throw invalid("Use simple default values in the signature for \(name).")
          }
        }
        let signature = ScriptInterfaceExtractor.oneLine(function.signature)
        let docs = ScriptDeclarationCollector.documentation(function.leadingTrivia)
        guard signature.utf8.count <= 1024, docs.utf8.count <= 1024 else {
          throw invalid("Shorten the signature or documentation for \(name) to 1024 bytes each.")
        }
        guard displayable(signature), displayable(docs) else {
          throw invalid("Remove control characters from the signature or documentation for \(name).")
        }
        functions.append(Self(
          module: module, name: name,
          declaration: "extension \(module) {\n\(function.trimmedDescription)\n}",
          header: "static func \(name)\(signature)", documentation: docs))
      }
    }
    guard imports.subtracting(["HarmonyHSR"]).isSubset(of: Set(functions.map(\.module))) else {
      throw invalid("Import only HarmonyHSR and the App modules extended in this file.")
    }
    return functions
  }

  /// The tunnel recognizes control lines in script output. Never let a
  /// project declaration or doc comment introduce a second output line.
  private static func displayable(_ value: String) -> Bool {
    value.unicodeScalars.allSatisfy {
      !CharacterSet.controlCharacters.contains($0) && !CharacterSet.newlines.contains($0)
    }
  }
}

/// A project file that cannot contribute safe, unambiguous declarations.
package struct ProjectExtensionError: LocalizedError {
  package let file: String
  package let reason: String

  package init(file: String, reason: String) {
    self.file = file.unicodeScalars.contains {
      CharacterSet.controlCharacters.contains($0) || CharacterSet.newlines.contains($0)
    } ? "the file name" : file
    self.reason = reason
  }

  package var errorDescription: String? { "Check \(file) in Workflows/HSR. \(reason)" }
}

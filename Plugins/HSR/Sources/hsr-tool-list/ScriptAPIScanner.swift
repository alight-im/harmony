import SwiftSyntax

/// Collects the script SDK's public API across all its files: each type's
/// public functions with their header and doc comment, and the `HSR`
/// properties through which a script reaches a type's instance functions
/// (`HSR.files` reaches `HSRFileSystem`).
final class ScriptAPIScanner: SyntaxVisitor {
  /// One public function as a script sees it.
  struct Function {
    let isStatic: Bool
    let name: String
    let header: String
    let description: String
  }

  /// The public functions of each type, by type name.
  private(set) var functions: [String: [Function]] = [:]
  /// The `HSR` static properties: property name, then its type's name.
  private(set) var accessors: [(property: String, type: String)] = []
  private var typeStack: [String] = []

  init() { super.init(viewMode: .sourceAccurate) }

  override func visit(_ node: EnumDeclSyntax) -> SyntaxVisitorContinueKind {
    typeStack.append(node.name.text)
    return .visitChildren
  }
  override func visitPost(_ node: EnumDeclSyntax) { typeStack.removeLast() }

  override func visit(_ node: StructDeclSyntax) -> SyntaxVisitorContinueKind {
    typeStack.append(node.name.text)
    return .visitChildren
  }
  override func visitPost(_ node: StructDeclSyntax) { typeStack.removeLast() }

  override func visit(_ node: ExtensionDeclSyntax) -> SyntaxVisitorContinueKind {
    typeStack.append(node.extendedType.trimmedDescription)
    return .visitChildren
  }
  override func visitPost(_ node: ExtensionDeclSyntax) { typeStack.removeLast() }

  override func visit(_ node: FunctionDeclSyntax) -> SyntaxVisitorContinueKind {
    guard let type = typeStack.last, Self.isPublic(node.modifiers) else { return .skipChildren }
    // The signature a script sees: no body, attributes or access modifier,
    // and no `on:` machine, which every function takes and the Work prompt
    // states once (PLUGIN_ARCHITECTURE.md, Calls on another machine).
    var header = node.with(\.body, nil).with(\.attributes, [])
      .with(\.modifiers, node.modifiers.filter { $0.name.tokenKind != .keyword(.public) })
    header.signature.parameterClause.parameters = Self.withoutMachine(header.signature.parameterClause.parameters)
    header.leadingTrivia = []
    functions[type, default: []].append(
      Function(
        isStatic: node.modifiers.contains { $0.name.tokenKind == .keyword(.static) },
        name: node.name.text,
        header: header.trimmedDescription.replacing("\n", with: " "),
        description: Self.documentation(node.leadingTrivia)))
    return .skipChildren
  }

  override func visit(_ node: VariableDeclSyntax) -> SyntaxVisitorContinueKind {
    guard typeStack.last == "HSR", Self.isPublic(node.modifiers),
      node.modifiers.contains(where: { $0.name.tokenKind == .keyword(.static) })
    else { return .skipChildren }
    for binding in node.bindings {
      guard let name = binding.pattern.as(IdentifierPatternSyntax.self)?.identifier.text,
        let type = binding.typeAnnotation?.type.trimmedDescription
      else { continue }
      accessors.append((name, type))
    }
    return .skipChildren
  }

  /// The parameters without the `on machine:` one, the last kept one ending
  /// without a comma.
  private static func withoutMachine(_ parameters: FunctionParameterListSyntax) -> FunctionParameterListSyntax {
    var kept: [FunctionParameterSyntax] = parameters.filter {
      !($0.firstName.text == "on" && $0.secondName?.text == "machine")
    }
    if let last = kept.popLast() { kept.append(last.with(\.trailingComma, nil).with(\.trailingTrivia, [])) }
    return FunctionParameterListSyntax(kept)
  }

  private static func isPublic(_ modifiers: DeclModifierListSyntax) -> Bool {
    modifiers.contains { $0.name.tokenKind == .keyword(.public) }
  }

  /// The `///` lines before a declaration, without their slashes.
  private static func documentation(_ trivia: Trivia) -> String {
    trivia.compactMap { piece -> String? in
      if case .docLineComment(let text) = piece {
        return String(text.dropFirst(3)).trimmingCharacters(in: .whitespaces)
      }
      return nil
    }
    .joined(separator: " ")
  }
}

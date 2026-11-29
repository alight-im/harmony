import Foundation
import SwiftSyntax

/// Collects the declarations of a script API's files: every type and
/// extension with its nesting, functions, stored properties, enum cases and
/// initializers, as the extractor needs them (PLUGIN_ARCHITECTURE.md,
/// Script interfaces).
final class ScriptDeclarationCollector: SyntaxVisitor {
  /// One type or extension body, keyed by the type's qualified name.
  struct Body {
    var kind: Kind
    var isPublic: Bool
    var documentation: String
    var inherited: [String]
    var functions: [FunctionDeclSyntax] = []
    var properties: [VariableDeclSyntax] = []
    var cases: [EnumCaseElementSyntax] = []
    var caseDocumentation: [String: String] = [:]
    var initializers: [InitializerDeclSyntax] = []

    enum Kind { case structure, enumeration, other, extension_ }
  }

  /// Every declaration of each type: its own body first, then its
  /// extensions', in file order.
  private(set) var bodies: [String: [Body]] = [:]
  /// Qualified type names in the order they were first declared.
  private(set) var order: [String] = []
  private var stack: [String] = []

  init() { super.init(viewMode: .sourceAccurate) }

  private func open(_ name: String, _ body: Body) {
    if bodies[name] == nil { order.append(name) }
    bodies[name, default: []].append(body)
    stack.append(name)
  }

  private func qualified(_ name: String) -> String {
    stack.last.map { "\($0).\(name)" } ?? name
  }

  private func inherited(_ clause: InheritanceClauseSyntax?) -> [String] {
    clause?.inheritedTypes.map { $0.type.trimmedDescription } ?? []
  }

  override func visit(_ node: StructDeclSyntax) -> SyntaxVisitorContinueKind {
    open(qualified(node.name.text), Body(
      kind: .structure, isPublic: Self.isPublic(node.modifiers), documentation: Self.documentation(node.leadingTrivia),
      inherited: inherited(node.inheritanceClause)))
    return .visitChildren
  }
  override func visitPost(_ node: StructDeclSyntax) { stack.removeLast() }

  override func visit(_ node: EnumDeclSyntax) -> SyntaxVisitorContinueKind {
    open(qualified(node.name.text), Body(
      kind: .enumeration, isPublic: Self.isPublic(node.modifiers), documentation: Self.documentation(node.leadingTrivia),
      inherited: inherited(node.inheritanceClause)))
    return .visitChildren
  }
  override func visitPost(_ node: EnumDeclSyntax) { stack.removeLast() }

  override func visit(_ node: ClassDeclSyntax) -> SyntaxVisitorContinueKind {
    open(qualified(node.name.text), Body(
      kind: .other, isPublic: Self.isPublic(node.modifiers), documentation: "", inherited: []))
    return .visitChildren
  }
  override func visitPost(_ node: ClassDeclSyntax) { stack.removeLast() }

  override func visit(_ node: ProtocolDeclSyntax) -> SyntaxVisitorContinueKind { .skipChildren }

  override func visit(_ node: ExtensionDeclSyntax) -> SyntaxVisitorContinueKind {
    // An extension names its type fully; it never nests in another.
    let name = node.extendedType.trimmedDescription
    if bodies[name] == nil { order.append(name) }
    bodies[name, default: []].append(Body(
      kind: .extension_, isPublic: Self.isPublic(node.modifiers), documentation: "",
      inherited: inherited(node.inheritanceClause)))
    stack.append(name)
    return .visitChildren
  }
  override func visitPost(_ node: ExtensionDeclSyntax) { stack.removeLast() }

  /// Changes the body being visited: the innermost type's latest one.
  private func current(_ change: (inout Body) -> Void) {
    guard let type = stack.last, var list = bodies[type], !list.isEmpty else { return }
    change(&list[list.count - 1])
    bodies[type] = list
  }

  override func visit(_ node: FunctionDeclSyntax) -> SyntaxVisitorContinueKind {
    current { $0.functions.append(node) }
    return .skipChildren
  }

  override func visit(_ node: VariableDeclSyntax) -> SyntaxVisitorContinueKind {
    current { $0.properties.append(node) }
    return .skipChildren
  }

  override func visit(_ node: InitializerDeclSyntax) -> SyntaxVisitorContinueKind {
    current { $0.initializers.append(node) }
    return .skipChildren
  }

  override func visit(_ node: EnumCaseDeclSyntax) -> SyntaxVisitorContinueKind {
    let documentation = Self.documentation(node.leadingTrivia)
    current { body in
      for element in node.elements {
        body.cases.append(element)
        body.caseDocumentation[element.name.text] = documentation
      }
    }
    return .skipChildren
  }

  // Code inside bodies never declares API.
  override func visit(_ node: CodeBlockSyntax) -> SyntaxVisitorContinueKind { .skipChildren }

  static func isPublic(_ modifiers: DeclModifierListSyntax) -> Bool {
    modifiers.contains { $0.name.tokenKind == .keyword(.public) || $0.name.tokenKind == .keyword(.open) }
  }

  static func isStatic(_ modifiers: DeclModifierListSyntax) -> Bool {
    modifiers.contains { $0.name.tokenKind == .keyword(.static) }
  }

  /// The `///` lines before a declaration, without their slashes, joined
  /// into one paragraph.
  static func documentation(_ trivia: Trivia) -> String {
    trivia.compactMap { piece -> String? in
      if case .docLineComment(let text) = piece {
        return String(text.dropFirst(3)).trimmingCharacters(in: .whitespaces)
      }
      return nil
    }
    .joined(separator: " ")
    .trimmingCharacters(in: .whitespaces)
  }
}


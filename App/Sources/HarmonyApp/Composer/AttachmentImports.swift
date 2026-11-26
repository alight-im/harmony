import Foundation
import HarmonyCore
import UniformTypeIdentifiers

/// Turns picked files into composer attachments.
enum AttachmentImports {
  /// The files at `urls` (from the file importer), skipping folders.
  @concurrent
  static func attachments(from urls: [URL]) async throws -> [PendingAttachment] {
    try urls.compactMap(attachment(from:))
  }

  private static func attachment(from url: URL) throws -> PendingAttachment? {
    let didAccess = url.startAccessingSecurityScopedResource()
    defer { if didAccess { url.stopAccessingSecurityScopedResource() } }
    let values = try url.resourceValues(forKeys: [.isRegularFileKey, .contentTypeKey, .nameKey])
    guard values.isRegularFile == true else { return nil }
    let data = try Data(contentsOf: url, options: .mappedIfSafe)
    let type = values.contentType ?? UTType(filenameExtension: url.pathExtension) ?? .data
    let mimeType = type.preferredMIMEType ?? "application/octet-stream"
    return PendingAttachment(
      filename: values.name ?? url.lastPathComponent, mimeType: mimeType, kind: kind(of: type, mimeType: mimeType),
      data: Data(data))
  }

  /// A picked photo's bytes as an attachment.
  static func photo(_ data: Data, type: UTType?) -> PendingAttachment {
    let type = type ?? .jpeg
    return PendingAttachment(
      filename: "Photo-\(UUID().uuidString.prefix(8).lowercased()).\(type.preferredFilenameExtension ?? "jpg")",
      mimeType: type.preferredMIMEType ?? "image/jpeg", kind: .image, data: data)
  }

  static func kind(of type: UTType, mimeType: String) -> AttachmentKind {
    if type.conforms(to: .image) || mimeType.hasPrefix("image/") { return .image }
    if type.conforms(to: .sourceCode) || mimeType.contains("json") || mimeType.contains("xml") { return .code }
    return .file
  }
}

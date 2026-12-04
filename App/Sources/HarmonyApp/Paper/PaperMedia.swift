import Foundation
import HarmonyClient
import HarmonyCore
import SwiftUI
import UniformTypeIdentifiers

enum PaperMediaAction { case image, sketch, visualize, video, audio, file }

/// A portable Markdown link. Only canonical local identifiers can request
/// account files. Never follow URLs supplied in a page or trust a path.
struct PaperMedia: Equatable {
  static let limit = 50 * 1024 * 1024
  let id: UUID
  let name: String
  let size: Int
  var file: String { id.uuidString.lowercased() }
  var type: UTType { UTType(filenameExtension: (name as NSString).pathExtension) ?? .data }

  init?(id: UUID, name: String, size: Int) {
    guard !name.isEmpty, name.first != ".", name.utf8.count <= 240,
          name.rangeOfCharacter(from: .controlCharacters) == nil,
          !name.contains("/"), !name.contains("\\"), (0...Self.limit).contains(size) else { return nil }
    self.id = id
    self.name = name
    self.size = size
  }

  var markdown: String {
    let label = name.replacingOccurrences(of: "]", with: "］").replacingOccurrences(of: "[", with: "［")
    return (type.conforms(to: .image) ? "!" : "") + "[\(label)](harmony-file:\(file)?size=\(size))"
  }

  init?(markdown: String) {
    let value = markdown.hasPrefix("!") ? markdown.dropFirst() : markdown[...]
    guard value.first == "[", value.last == ")", let separator = value.range(of: "](harmony-file:") else { return nil }
    let parts = value[separator.upperBound...].dropLast().components(separatedBy: "?size=")
    guard parts.count == 2, let id = UUID(uuidString: parts[0]), let size = Int(parts[1]) else { return nil }
    self.init(id: id, name: String(value[value.index(after: value.startIndex)..<separator.lowerBound]), size: size)
    guard self.markdown == markdown else { return nil }
  }
}

struct PaperMediaRow: View {
  let media: PaperMedia
  @State private var preview = false

  var body: some View {
    Button { preview = true } label: {
      if media.type.conforms(to: .image) {
        AttachmentImageView(file: media.file, maxPixels: 1500, contentMode: .fit)
          .frame(maxWidth: .infinity, minHeight: 116, maxHeight: 420)
          .clipShape(RoundedRectangle(cornerRadius: 12))
      } else {
        HStack(spacing: 12) {
          Image(systemName: media.type.conforms(to: .movie) ? "video" : media.type.conforms(to: .audio) ? "waveform" : "doc")
          Text(media.name).lineLimit(2)
          Spacer()
          Text(ByteCountFormatter.string(fromByteCount: Int64(media.size), countStyle: .file))
            .font(.caption).foregroundStyle(.secondary)
        }
        .padding(14)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 12))
      }
    }
    .buttonStyle(.plain)
    .accessibilityLabel("Open \(media.name)")
    .sheet(isPresented: $preview) {
      FilePreviewView(file: media.file, filename: media.name,
                      mimeType: media.type.preferredMIMEType ?? "application/octet-stream", size: Int64(media.size))
    }
  }
}

#if os(iOS)
  import PencilKit
  import PhotosUI
  import Charts

  @MainActor @Observable
  final class PaperImport {
    var showPhotos = false
    var showFiles = false
    var showSketch = false
    var showChart = false
    var filter = UTType.data
    var photo: PhotosPickerItem?
    var target: String?
    var isUploading = false
    var failure: String?

    func begin(_ action: PaperMediaAction, document: PaperDocument) {
      guard !isUploading else { return }
      target = document.focusedLineID
      document.endEditing()
      document.isTitleFocused = false
      switch action {
      case .image: filter = .image; showPhotos = true
      case .video: filter = .movie; showPhotos = true
      case .audio: filter = .audio; showFiles = true
      case .file: filter = .data; showFiles = true
      case .sketch: showSketch = true
      case .visualize: showChart = true
      }
    }

    func upload(to document: PaperDocument, files: FileTransfer?,
                read: @escaping @Sendable () async throws -> (Data, String)) {
      guard !isUploading else { return }
      guard let files else { failure = "Connect to Harmony to add a file."; return }
      let anchor = target
      isUploading = true
      Task {
        defer { isUploading = false }
        do {
          let (data, name) = try await read()
          guard let media = PaperMedia(id: UUID(), name: name, size: data.count) else {
            failure = "Choose a file up to 50 MB with a shorter, visible filename."
            return
          }
          _ = try await files.upload(data, file: media.file)
          guard !document.isDeleted else { return }
          document.insert(PaperLine(id: document.newBlockID(), kind: .text, text: media.markdown), after: anchor)
          await document.save()
        } catch {
          failure = "Couldn’t add the file. \(error.localizedDescription)"
        }
      }
    }
  }

  struct PaperPickers: ViewModifier {
    let document: PaperDocument
    @Bindable var picker: PaperImport
    @Environment(AppModel.self) private var app

    func body(content: Content) -> some View {
      content
        .photosPicker(isPresented: $picker.showPhotos, selection: $picker.photo,
                      matching: picker.filter == .movie ? .videos : .images, preferredItemEncoding: .current)
        .onChange(of: picker.photo) { _, item in
          guard let item else { return }
          picker.photo = nil
          let filter = picker.filter
          picker.upload(to: document, files: app.files) {
            guard let data = try await item.loadTransferable(type: Data.self) else { throw CocoaError(.fileReadCorruptFile) }
            let ext = item.supportedContentTypes.first { $0.conforms(to: filter) }?.preferredFilenameExtension
            return (data, filter == .movie ? "Video." + (ext ?? "mov") : "Photo." + (ext ?? "jpg"))
          }
        }
        .fileImporter(isPresented: $picker.showFiles, allowedContentTypes: [picker.filter]) { result in
          picker.upload(to: document, files: app.files) {
            let url = try result.get()
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            guard let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
                  size <= PaperMedia.limit else { throw CocoaError(.fileReadTooLarge) }
            return (try Data(contentsOf: url), url.lastPathComponent)
          }
        }
        .sheet(isPresented: $picker.showSketch) {
          PaperSketch { data in picker.upload(to: document, files: app.files) { (data, "Sketch.png") } }
        }
        .sheet(isPresented: $picker.showChart) {
          PaperChart(document: document) { data in picker.upload(to: document, files: app.files) { (data, "Chart.png") } }
        }
        .overlay(alignment: .bottom) {
          if picker.isUploading {
            ProgressView("Adding file…").padding().background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
          }
        }
        .alert("Paper", isPresented: Binding(get: { picker.failure != nil }, set: { if !$0 { picker.failure = nil } })) {
          Button("OK") { picker.failure = nil }
        } message: { Text(picker.failure ?? "") }
    }
  }

  private struct PaperSketch: View {
    let insert: (Data) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var canvas = PKCanvasView()
    @State private var erasing = false
    @State private var failed = false

    var body: some View {
      NavigationStack {
        Drawing(canvas: canvas, erasing: erasing)
          .navigationTitle("Sketch")
          .navigationBarTitleDisplayMode(.inline)
          .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .primaryAction) {
              Button(erasing ? "Pen" : "Eraser", systemImage: erasing ? "pencil" : "eraser") { erasing.toggle() }
            }
            ToolbarItem(placement: .confirmationAction) {
              Button("Insert") {
                guard !canvas.drawing.strokes.isEmpty, !canvas.bounds.isEmpty else { failed = true; return }
                let image = UIGraphicsImageRenderer(bounds: canvas.bounds).image { context in
                  UIColor.white.setFill()
                  context.fill(canvas.bounds)
                  canvas.drawing.image(from: canvas.bounds, scale: 2).draw(in: canvas.bounds)
                }
                guard let data = image.pngData() else { failed = true; return }
                insert(data)
                dismiss()
              }
            }
          }
          .alert("Draw something before inserting.", isPresented: $failed) { Button("OK") {} }
      }
    }

    struct Drawing: UIViewRepresentable {
      let canvas: PKCanvasView
      let erasing: Bool
      func makeUIView(context: Context) -> PKCanvasView {
        canvas.drawingPolicy = .anyInput
        canvas.overrideUserInterfaceStyle = .light
        canvas.backgroundColor = .white
        return canvas
      }
      func updateUIView(_ view: PKCanvasView, context: Context) {
        if erasing { view.tool = PKEraserTool(.vector) }
        else { view.tool = PKInkingTool(.pen, color: .black, width: 4) }
      }
    }
  }

  private struct PaperChart: View {
    let document: PaperDocument
    let insert: (Data) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var source = ""
    @State private var failure = false

    struct Point: Identifiable {
      var id: Int
      var label: String
      var value: Double
    }

    private var points: [Point] {
      source.split(whereSeparator: \.isNewline).enumerated().compactMap { index, row in
        guard let split = row.lastIndex(where: { ",:\t ".contains($0) }),
              let value = Double(row[row.index(after: split)...]), value.isFinite else { return nil }
        let label = row[..<split].trimmingCharacters(in: CharacterSet(charactersIn: ",:\t "))
        return label.isEmpty ? nil : Point(id: index, label: label, value: value)
      }
    }

    private var chart: some View {
      Chart(points) { point in
        BarMark(x: .value("Label", point.label), y: .value("Value", point.value))
      }
      .padding()
    }

    var body: some View {
      NavigationStack {
        VStack(alignment: .leading) {
          if !points.isEmpty { chart.frame(height: 220) }
          Text("Enter one label and number per line, separated by a comma.").foregroundStyle(.secondary)
          TextEditor(text: $source)
        }
        .padding()
        .onAppear {
          source = document.lines.filter(\.isTextual).map { PaperInlineMarkdown.plainText($0.text) }
            .filter { $0.last?.isNumber == true }.joined(separator: "\n")
        }
        .navigationTitle("Visualize")
        .toolbar {
          ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
          ToolbarItem(placement: .confirmationAction) {
            Button("Insert") {
              let renderer = ImageRenderer(content: chart.frame(width: 640, height: 360)
                .background(.white).environment(\.colorScheme, .light))
              renderer.scale = 2
              guard let data = renderer.uiImage?.pngData() else { failure = true; return }
              insert(data)
              dismiss()
            }.disabled(points.isEmpty)
          }
        }
        .alert("Couldn’t render the chart.", isPresented: $failure) { Button("OK") {} }
      }
    }
  }
#endif

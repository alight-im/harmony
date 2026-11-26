import PDFKit
import SwiftUI

/// A PDF's pages, scrolled and zoomed by PDFKit.
#if os(iOS)
  struct PDFDocumentView: UIViewRepresentable {
    let data: Data

    func makeUIView(context: Context) -> PDFView {
      let view = PDFView()
      view.autoScales = true
      view.document = PDFDocument(data: data)
      return view
    }

    func updateUIView(_ view: PDFView, context: Context) {}
  }
#else
  struct PDFDocumentView: NSViewRepresentable {
    let data: Data

    func makeNSView(context: Context) -> PDFView {
      let view = PDFView()
      view.autoScales = true
      view.document = PDFDocument(data: data)
      return view
    }

    func updateNSView(_ view: PDFView, context: Context) {}
  }
#endif

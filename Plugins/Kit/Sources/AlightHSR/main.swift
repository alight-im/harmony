import Foundation
import HarmonyHSR

private struct NewPage: Codable, Sendable {
  var title: String
  var parent: String?
}

private struct Children: Codable, Sendable {
  var parent: String?
}

HarmonyHSRPlugin.run { request in
  switch request.operation {
  case "pages.list":
    let pages = try HSR.pages.list()
    let sorted: [HSRPage] = try HSR.app(request.appID).callHelper("pages.sort", request: pages, as: [HSRPage].self)
    return try JSONEncoder().encode(sorted)

  case "pages.children":
    let input = try JSONDecoder().decode(Children.self, from: request.payload)
    let pages = try HSR.pages.list()
    let result: [HSRPage] = try HSR.app(request.appID).callHelper(
      "pages.children", request: HSRPageChildrenRequest(pages: pages, parent: input.parent), as: [HSRPage].self)
    return try JSONEncoder().encode(result)

  case "pages.create":
    let input = try JSONDecoder().decode(NewPage.self, from: request.payload)
    let pages = try HSR.pages.list()
    let page: HSRPage = try HSR.app(request.appID).callHelper(
      "pages.create", request: HSRPageCreateRequest(pages: pages, title: input.title, parent: input.parent), as: HSRPage.self)
    try HSR.pages.save(page)
    return try JSONEncoder().encode(page)

  case "pages.delete":
    let input = try JSONDecoder().decode(HSRPageID.self, from: request.payload)
    let pages = try HSR.pages.list()
    let ids: [String] = try HSR.app(request.appID).callHelper(
      "pages.descendants", request: HSRPageDeleteRequest(pages: pages, id: input.id), as: [String].self)
    for id in ids { try HSR.pages.delete(id: id) }
    return try JSONEncoder().encode(ids)

  default:
    throw AlightHSRError.unsupportedOperation(request.operation)
  }
}

private enum AlightHSRError: Error, LocalizedError {
  case unsupportedOperation(String)
  var errorDescription: String? {
    if case .unsupportedOperation(let operation) = self { return "Alight does not support \(operation)." }
    return nil
  }
}

import Foundation
import HarmonyHSR

HarmonyHSRPlugin.run { request in
  switch request.operation {
  case "pages.sort":
    let pages = try JSONDecoder().decode([HSRPage].self, from: request.payload)
    return try JSONEncoder().encode(pages.sorted(by: pageOrder))

  case "pages.children":
    let input = try JSONDecoder().decode(HSRPageChildrenRequest.self, from: request.payload)
    let children = input.pages.filter { $0.parent == input.parent }.sorted(by: pageOrder)
    return try JSONEncoder().encode(children)

  case "pages.create":
    let input = try JSONDecoder().decode(HSRPageCreateRequest.self, from: request.payload)
    let siblings = input.pages.filter { $0.parent == input.parent }
    let now = Int64((Date.now.timeIntervalSince1970 * 1_000).rounded())
    let page = HSRPage(
      id: UUID().uuidString.lowercased(), parent: input.parent, title: input.title,
      order: (siblings.map(\.order).max() ?? 0) + 1, created: now, updated: now)
    return try JSONEncoder().encode(page)

  case "pages.descendants":
    let input = try JSONDecoder().decode(HSRPageDeleteRequest.self, from: request.payload)
    let children = Dictionary(grouping: input.pages, by: \.parent)
    var result: [String] = []
    var pending = [input.id]
    var visited: Set<String> = []
    while let page = pending.popLast() {
      guard visited.insert(page).inserted else { continue }
      result.append(page)
      pending += (children[page] ?? []).map(\.id)
    }
    return try JSONEncoder().encode(result)

  default:
    throw AlightHelperError.unsupportedOperation(request.operation)
  }
}

private func pageOrder(_ left: HSRPage, _ right: HSRPage) -> Bool {
  left.order == right.order ? left.title.localizedStandardCompare(right.title) == .orderedAscending : left.order < right.order
}

private enum AlightHelperError: Error, LocalizedError {
  case unsupportedOperation(String)
  var errorDescription: String? {
    if case .unsupportedOperation(let operation) = self { return "Alight Helper does not support \(operation)." }
    return nil
  }
}

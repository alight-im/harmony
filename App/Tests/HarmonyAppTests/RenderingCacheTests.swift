import Testing
@testable import HarmonyApp

@Suite @MainActor
struct RenderingCacheTests {
  @Test func scrollingAndStreamingReleaseOldValues() {
    let cache = RenderingCache<Int, String>(count: 8, bytes: 48)
    for index in 0..<10_000 {
      let size = 1 + index % 20
      cache.insert(String(index), for: index, cost: size)
      cache.insert("duplicate", for: index, cost: size)
      if cache.cost > 48 || cache[index] != String(index) || cache[index - 8] != nil {
        Issue.record("A streaming update retained too much or lost the current value")
        return
      }
    }
    cache.insert("too large", for: -1, cost: 49)
    #expect(cache[-1] == nil && cache[9999] != nil)
    cache.removeAll()
    #expect(cache.cost == 0 && cache[9999] == nil)
    cache.insert("fresh", for: 0, cost: 48)
    #expect(cache[0] == "fresh")
  }

  @Test func pressureReleasesRetainedObjects() {
    final class Image {}
    let cache = RenderingCache<String, Image>(count: 2, bytes: 2)
    weak var first: Image?
    do {
      let image = Image()
      first = image
      cache.insert(image, for: "first", cost: 1)
    }
    #expect(first != nil)
    cache.insert(Image(), for: "large", cost: 2)
    #expect(first == nil)
    weak var large: Image?
    large = cache["large"]
    cache.removeAll()
    #expect(large == nil)
  }
}

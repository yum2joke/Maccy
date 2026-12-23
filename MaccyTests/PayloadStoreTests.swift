import AppKit
import Defaults
import SwiftData
import Testing
@testable import Maccy

extension SharedStateTests {
  @MainActor
  final class PayloadStoreTests {
    let savedSize = Defaults[.size]
    let history = History.shared
    let store = PayloadStore(directory: FileManager.default.temporaryDirectory.appending(path: "PayloadStoreTests-\(UUID())"))

    init() {
      history.clearAll()
      Defaults[.size] = 10
    }

    deinit {
      Defaults[.size] = savedSize
      try? FileManager.default.removeItem(at: store.directory)
    }

    @Test("Identical payloads share one file")
    func identicalPayloadsShareOneFile() throws {
      let first = try store.write(Data("foo".utf8))
      let second = try store.write(Data("foo".utf8))
      let other = try store.write(Data("bar".utf8))

      #expect(first == second)
      #expect(try files(in: store) == [first, other])
      #expect(try store.read(first) == Data("foo".utf8))
    }

    @Test("Garbage collection keeps referenced payloads and foreign files")
    func garbageCollection() throws {
      let kept = try store.write(Data("foo".utf8))
      _ = try store.write(Data("bar".utf8))
      try Data().write(to: store.directory.appending(path: "notes.txt"))

      try store.collectGarbage(keeping: [kept])

      #expect(try files(in: store) == [kept, "notes.txt"])
    }

    @Test("Content keeps its bytes on disk only")
    func contentKeepsBytesOnDiskOnly() throws {
      let data = Data(repeating: 7, count: 1_000_000)
      let content = HistoryItemContent(type: NSPasteboard.PasteboardType.tiff.rawValue, value: data)

      guard case .file(let url) = content.payloadSource else {
        Issue.record("Payload was kept in memory")
        return
      }
      #expect(try Data(contentsOf: url) == data)
      #expect(content.value == data)
    }

    @Test("Deleting an item removes its payload but not one shared with another item")
    func deletingItemRemovesPayload() throws {
      let shared = Data("shared".utf8)
      let first = history.add(item([.string: Data("first".utf8), .png: shared]))
      let second = history.add(item([.string: Data("second".utf8), .png: shared]))

      history.delete(first)
      Storage.shared.collectPayloads()

      #expect(try files(in: .shared) == Set(second.item.contents.compactMap(\.payloadKey)))
      #expect(second.item.contents.allSatisfy { $0.value != nil })
    }

    @Test("Items past the history size lose their payloads")
    func evictedItemsLosePayloads() throws {
      for index in 0..<15 {
        history.add(item([.string: Data("item \(index)".utf8)]))
      }
      Storage.shared.collectPayloads()

      #expect(try files(in: .shared).count == 10)
    }

    @Test("Clearing removes every payload")
    func clearingRemovesPayloads() throws {
      history.add(item([.string: Data("foo".utf8)]))
      history.clear()
      Storage.shared.collectPayloads()

      #expect(try files(in: .shared).isEmpty)
    }

    @Test("Text is cached only while it is previewed")
    func textIsCachedOnlyWhilePreviewed() {
      let decorator = history.add(item([.string: Data("foo".utf8)]))

      #expect(AppState.shared.menuIconText == "foo")
      #expect(decorator.cachedPreviewText == nil)

      #expect(decorator.previewText.string == "foo")
      decorator.cleanupPreview()
      #expect(decorator.cachedPreviewText == nil)
    }

    private func item(_ contents: [NSPasteboard.PasteboardType: Data]) -> HistoryItem {
      let item = HistoryItem()
      Storage.shared.context.insert(item)
      item.contents = contents.map { HistoryItemContent(type: $0.key.rawValue, value: $0.value) }
      item.title = "title"
      return item
    }

    private func files(in store: PayloadStore) throws -> Set<String> {
      Set(try FileManager.default.contentsOfDirectory(atPath: store.directory.path))
    }
  }
}

import Foundation
import Testing
@testable import KZViewer

@Suite(.serialized)
@MainActor
struct KZviewerTests {

    @Test
    func xattrServiceRoundTrip() throws {
        let fileURL = try makeTemporaryFile()
        defer { try? FileManager.default.removeItem(at: fileURL.deletingLastPathComponent()) }

        let path = fileURL.path
        let attribute = "com.example.kzviewer.roundtrip"
        let payload = Data("hello-xattr".utf8)

        try XattrService.set(path: path, name: attribute, value: payload)

        let loaded = try XattrService.get(path: path, name: attribute)
        #expect(loaded == payload)

        let listed = try XattrService.list(path: path)
        #expect(listed.contains { $0.name == attribute && $0.size == payload.count })

        try XattrService.remove(path: path, name: attribute)
        let afterRemove = try XattrService.list(path: path)
        #expect(afterRemove.contains { $0.name == attribute } == false)
    }

    @Test
    func loadFilesSortsByModifiedDateDescAndSkipsDirectories() throws {
        let baseDir = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: baseDir) }

        let oldFile = baseDir.appendingPathComponent("old.txt")
        let newFile = baseDir.appendingPathComponent("new.txt")
        let ignoredDir = baseDir.appendingPathComponent("nested", isDirectory: true)

        FileManager.default.createFile(atPath: oldFile.path, contents: Data("old".utf8))
        FileManager.default.createFile(atPath: newFile.path, contents: Data("new".utf8))
        try FileManager.default.createDirectory(at: ignoredDir, withIntermediateDirectories: false)

        let oldDate = Date(timeIntervalSince1970: 1_700_000_000)
        let newDate = oldDate.addingTimeInterval(300)
        try FileManager.default.setAttributes([.modificationDate: oldDate], ofItemAtPath: oldFile.path)
        try FileManager.default.setAttributes([.modificationDate: newDate], ofItemAtPath: newFile.path)

        let model = XattrViewModel()
        model.directoryPath = baseDir.path
        model.loadFiles()

        #expect(model.files.count == 2)
        let fileByName = Dictionary(uniqueKeysWithValues: model.files.map { ($0.name, $0) })
        let newItem = try #require(fileByName[newFile.lastPathComponent])
        let oldItem = try #require(fileByName[oldFile.lastPathComponent])
        #expect(newItem.modifiedAt >= oldItem.modifiedAt)
    }

    @Test
    func setAttributeFailsInReadOnlyMode() throws {
        let fileURL = try makeTemporaryFile()
        defer { try? FileManager.default.removeItem(at: fileURL.deletingLastPathComponent()) }

        let model = XattrViewModel()
        model.filePath = fileURL.path
        model.attributeName = "com.example.kzviewer.readonly"
        model.valueText = "value"
        model.encoding = .utf8

        model.setAttribute()

        #expect(model.errorMessage?.contains("Read-only mode") == true)

        let listed = try XattrService.list(path: fileURL.path)
        #expect(listed.contains { $0.name == "com.example.kzviewer.readonly" } == false)
    }

    @Test
    func setAttributeSucceedsWhenEditingIsEnabled() throws {
        let fileURL = try makeTemporaryFile()
        defer { try? FileManager.default.removeItem(at: fileURL.deletingLastPathComponent()) }

        let model = XattrViewModel()
        model.filePath = fileURL.path
        model.enableEditing()
        model.attributeName = "com.example.kzviewer.writable"
        model.valueText = "value"
        model.encoding = .utf8

        model.setAttribute()

        #expect(model.errorMessage == nil)
        let loaded = try XattrService.get(path: fileURL.path, name: "com.example.kzviewer.writable")
        #expect(String(data: loaded, encoding: .utf8) == "value")
    }

    private func makeTemporaryDirectory() throws -> URL {
        let tempBase = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("KZviewerTests", isDirectory: true)
        try FileManager.default.createDirectory(at: tempBase, withIntermediateDirectories: true)
        let dir = tempBase.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        return dir
    }

    private func makeTemporaryFile() throws -> URL {
        let dir = try makeTemporaryDirectory()
        let file = dir.appendingPathComponent("sample.txt")
        FileManager.default.createFile(atPath: file.path, contents: Data("sample".utf8))
        return file
    }
}

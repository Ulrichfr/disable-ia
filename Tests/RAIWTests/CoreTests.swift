import Foundation
import Testing
@testable import RAIWCore

@Test func outputNameKeepsTheSourceNameInACleanFolder() {
    let name = OutputNames.fileName(
        stem: "photo",
        extension: "png",
        existingLowercased: [],
        reservedLowercased: [],
        overwrite: false,
        avoidLowercased: []
    )
    #expect(name == "photo.png")
}

@Test func outputNameSkipsAnExistingFileUnlessOverwriteIsOn() {
    let kept = OutputNames.fileName(
        stem: "photo",
        extension: "png",
        existingLowercased: ["photo.png"],
        reservedLowercased: [],
        overwrite: false,
        avoidLowercased: []
    )
    let replaced = OutputNames.fileName(
        stem: "photo",
        extension: "png",
        existingLowercased: ["photo.png"],
        reservedLowercased: [],
        overwrite: true,
        avoidLowercased: []
    )
    #expect(kept == "photo-2.png")
    #expect(replaced == "photo.png")
}

@Test func outputNameNeverOverwritesTheSourceOrAReservedName() {
    let besideSource = OutputNames.fileName(
        stem: "photo",
        extension: "png",
        existingLowercased: ["photo.png"],
        reservedLowercased: [],
        overwrite: true,
        avoidLowercased: ["photo.png"]
    )
    let second = OutputNames.fileName(
        stem: "photo",
        extension: "png",
        existingLowercased: [],
        reservedLowercased: ["photo.png"],
        overwrite: true,
        avoidLowercased: []
    )
    #expect(besideSource == "photo-2.png")
    #expect(second == "photo-2.png")
}

@Test func identifyParserReadsTheJSONObjectAndIgnoresABraceInsideAString() {
    let stdout = """
    bannière inutile
    {
      "is_ai_generated": true,
      "platform": "Google Gemini",
      "confidence": "high",
      "ai_source_kind": "enhanced",
      "watermarks": [],
      "caveats": ["une phrase avec } à l'intérieur"],
      "integrity_clashes": ["deux vendeurs"],
      "c2pa_validation": {"integrity": "ok"},
      "signals": [{"name": "C2PA", "detail": "manifeste"}]
    }
    fin
    """
    let summary = IdentifyParse.parse(stdout: stdout)
    #expect(summary?.verdictText == "Photo réelle avec une zone générée")
    #expect(summary?.confidenceText == "Haute")
    #expect(summary?.platformText == "Google Gemini")
    #expect(summary?.watermarks == ["C2PA — manifeste"])
    #expect(summary?.caveats == ["une phrase avec } à l'intérieur"])
    #expect(summary?.clashes == ["deux vendeurs"])
}

@Test func imageCollectionSkipsHiddenFilesAndKeepsImages() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("raiw-tests-\(UUID().uuidString)", isDirectory: true)
    let nested = root.appendingPathComponent("lot", isDirectory: true)
    try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }

    try Data("a".utf8).write(to: nested.appendingPathComponent("a.PNG"))
    try Data("b".utf8).write(to: nested.appendingPathComponent("note.txt"))
    try Data("c".utf8).write(to: nested.appendingPathComponent(".cache.jpg"))
    try Data("d".utf8).write(to: root.appendingPathComponent("seul.heic"))

    let found = ImageFiles.collect(from: [root]).map(\.lastPathComponent)
    #expect(found == ["a.PNG", "seul.heic"])
}

@Test func imageCollectionReadsImagesInsideAZip() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("raiw-zip-\(UUID().uuidString)", isDirectory: true)
    let source = root.appendingPathComponent("source", isDirectory: true)
    let nested = source.appendingPathComponent("sous", isDirectory: true)
    try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }

    try Data("a".utf8).write(to: source.appendingPathComponent("a.PNG"))
    try Data("b".utf8).write(to: source.appendingPathComponent("note.txt"))
    try Data("c".utf8).write(to: nested.appendingPathComponent("b.jpg"))
    let archive = root.appendingPathComponent("lot.zip")
    let zip = Process()
    zip.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
    zip.currentDirectoryURL = source
    zip.arguments = ["-r", "-q", archive.path, "a.PNG", "note.txt", "sous"]
    try zip.run()
    zip.waitUntilExit()
    #expect(zip.terminationStatus == 0)

    let found = ImageFiles.collect(from: [archive]).map(\.lastPathComponent).sorted()
    #expect(found == ["a.PNG", "b.jpg"])
}

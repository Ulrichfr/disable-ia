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

@Test func sparkAddressReadsTheTokenFromThePrintedURL() throws {
    let parsed = try SparkAddress.parse(
        address: "http://192.168.1.20:8765/?token=abc-def",
        token: ""
    ).get()
    #expect(parsed.token == "abc-def")
    #expect(parsed.origin.absoluteString == "http://192.168.1.20:8765")
}

@Test func sparkAddressKeepsASeparateTokenAndAddsThePort() throws {
    let parsed = try SparkAddress.parse(address: "http://spark.local", token: "secret").get()
    #expect(parsed.origin.absoluteString == "http://spark.local:8765")
    #expect(parsed.token == "secret")
}

@Test func sparkAddressRejectsAnotherWebsite() {
    #expect(SparkAddress.parse(address: "https://example.com/photos", token: "secret") == .failure(.badAddress))
    #expect(SparkAddress.parse(address: "http://192.168.1.20:8765", token: "") == .failure(.emptyToken))
}

@Test func sparkSubmitStaysOnTheGivenComputer() throws {
    let address = try SparkAddress.parse(address: "http://192.168.1.20:8765", token: "secret").get()
    let request = SparkWire.submitRequest(
        address: address,
        files: [SparkUpload(name: "photo.png", data: Data("png".utf8))]
    )
    #expect(request.url?.absoluteString == "http://192.168.1.20:8765/api/jobs")
    #expect(request.value(forHTTPHeaderField: "X-RAIW-Token") == "secret")
    #expect(request.url?.query == nil)
    let body = String(decoding: request.httpBody ?? Data(), as: UTF8.self)
    #expect(body.contains("name=\"mode\""))
    #expect(body.contains("synthid"))
    #expect(body.contains("filename=\"photo.png\""))
    #expect(!body.contains("secret"))
}

@Test func sparkNamesNumberDuplicates() {
    #expect(SparkNames.batchNames(["photo.png", "photo.png"]) == ["photo.png", "photo-2.png"])
}

@Test func sparkReplyReadsAFinishedPhoto() throws {
    let raw = #"{"id":"0123456789abcdef0123456789abcdef","status":"done","processed":1,"total":1,"items":[{"id":"0","name":"photo.png","state":"cleaned","detail":"Régénération CUDA terminée.","has_output":true}]}"#
    let snapshot = try #require(SparkReply.snapshot(data: Data(raw.utf8)))
    #expect(snapshot.isFinished)
    #expect(snapshot.items[0].hasOutput)
    let address = try SparkAddress.parse(address: "http://10.0.0.2:8765", token: "t").get()
    let output = SparkWire.outputRequest(address: address, jobID: snapshot.id, itemID: "0")
    #expect(output?.url?.absoluteString == "http://10.0.0.2:8765/api/jobs/0123456789abcdef0123456789abcdef/items/0/output?download=1")
    #expect(SparkReply.snapshot(data: Data(#"{"id":"not-a-job","status":"done","processed":0,"total":0,"items":[]}"#.utf8)) == nil)
}

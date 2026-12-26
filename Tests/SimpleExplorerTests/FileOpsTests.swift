import XCTest
@testable import SimpleExplorer

final class FileOpsTests: XCTestCase {
    var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("se-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    @discardableResult
    func file(_ path: String, _ text: String = "x") throws -> URL {
        let url = dir.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
        return url
    }
    func text(_ path: String) -> String? { try? String(contentsOf: dir.appendingPathComponent(path), encoding: .utf8) }
    func sub(_ path: String) -> URL { dir.appendingPathComponent(path) }

    func testCopyInSameFolderMakesNumberedCopies() throws {
        let a = try file("a.txt")
        _ = FileOps.transfer([a], to: dir, move: false) { _ in .skip }
        _ = FileOps.transfer([a], to: dir, move: false) { _ in .skip }
        XCTAssertNotNil(text("a - Cópia.txt"))
        XCTAssertNotNil(text("a - Cópia (2).txt"))
    }

    func testMoveAndUndo() throws {
        let a = try file("a.txt", "A")
        try file("d/z.txt")
        let r = FileOps.transfer([a], to: sub("d"), move: true) { _ in .skip }
        XCTAssertEqual(r.errors, [])
        XCTAssertEqual(text("d/a.txt"), "A")
        XCTAssertNil(text("a.txt"))
        XCTAssertEqual(FileOps.undo(r.undo), [])
        XCTAssertEqual(text("a.txt"), "A")
    }

    func testConflictChoices() throws {
        let a = try file("a.txt", "novo")
        try file("d/a.txt", "antigo")
        _ = FileOps.transfer([a], to: sub("d"), move: false) { _ in .skip }
        XCTAssertEqual(text("d/a.txt"), "antigo")
        _ = FileOps.transfer([a], to: sub("d"), move: false) { _ in .keepBoth }
        XCTAssertEqual(text("d/a (2).txt"), "novo")
        let r = FileOps.transfer([a], to: sub("d"), move: false) { _ in .replace }
        XCTAssertEqual(text("d/a.txt"), "novo")
        XCTAssertEqual(FileOps.undo(r.undo), [])
        XCTAssertEqual(text("d/a.txt"), "antigo")
    }

    func testCannotMoveFolderIntoItself() throws {
        try file("p/q/x.txt")
        for target in ["p", "p/q"] {
            XCTAssertEqual(FileOps.transfer([sub("p")], to: sub(target), move: true) { _ in .replace }.errors.count, 1)
        }
        XCTAssertNotNil(text("p/q/x.txt"))
    }

    func testReplacingAncestorOfSourceIsRefused() throws {
        try file("foo/foo/x.txt")
        let r = FileOps.transfer([sub("foo/foo")], to: dir, move: true) { _ in .replace }
        XCTAssertEqual(r.errors.count, 1)
        XCTAssertNotNil(text("foo/foo/x.txt"))
    }

    func testRename() throws {
        let a = try file("a.txt", "A")
        try file("b.txt", "B")
        XCTAssertThrowsError(try FileOps.rename(a, to: "b.txt"))
        XCTAssertThrowsError(try FileOps.rename(a, to: "x/y"))
        XCTAssertThrowsError(try FileOps.rename(a, to: ""))
        XCTAssertEqual(try FileOps.rename(a, to: "A.txt").lastPathComponent, "A.txt")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path).sorted(), ["A.txt", "b.txt"])
        XCTAssertEqual(text("b.txt"), "B")
    }

    func testParsePath() throws {
        try file("com espaço/a.txt")
        let want = sub("com espaço").standardizedFileURL.path
        for s in [want, "\"\(want)\"", want.replacingOccurrences(of: " ", with: "\\ "), " com espaço ", "./com espaço"] {
            XCTAssertEqual(FileOps.parsePath(s, relativeTo: dir)?.path, want, s)
        }
        XCTAssertEqual(FileOps.parsePath("~", relativeTo: dir)?.path, NSHomeDirectory())
        XCTAssertNil(FileOps.parsePath("/nao/existe", relativeTo: dir))
    }

    func testListingSortsFoldersFirstAndHidesDotfiles() throws {
        try file("b10.txt"); try file("b2.txt"); try file("z/x"); try file(".oculto")
        let items = Listing.sorted(try Listing.contents(of: dir, showHidden: false), by: .name, ascending: true)
        XCTAssertEqual(items.map(\.name), ["z", "b2.txt", "b10.txt"])
        XCTAssertEqual(Listing.sorted(items, by: .name, ascending: false).first?.name, "z")
        XCTAssertEqual(try Listing.contents(of: dir, showHidden: true).count, 4)
        XCTAssertEqual(Listing.search("X", in: dir, showHidden: false).count, 3)
    }

    func testZipWithDashName() throws {
        let a = try file("-r.txt")
        XCTAssertEqual(try FileOps.zip([a]).lastPathComponent, "-r.zip")
    }
}

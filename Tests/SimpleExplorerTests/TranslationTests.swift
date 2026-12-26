import XCTest
@testable import SimpleExplorer

/// Valida todas as traduções em Resources/*.lproj contra os textos usados no código.
final class TranslationTests: XCTestCase {
    private let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private func matches(_ pattern: String, _ text: String, group: Int = 0) -> [String] {
        let range = NSRange(text.startIndex..., in: text)
        return try! NSRegularExpression(pattern: pattern).matches(in: text, range: range)
            .map { String(text[Range($0.range(at: group), in: text)!]) }
    }
    private func languages() throws -> [URL] {
        try FileManager.default.contentsOfDirectory(at: root.appendingPathComponent("Resources"), includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "lproj" }
    }
    private func dictionary(_ lang: URL, _ file: String) throws -> [String: Any] {
        let data = try Data(contentsOf: lang.appendingPathComponent(file))
        return try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
    }

    func testEveryLanguageIsComplete() throws {
        let sources = root.appendingPathComponent("Sources/SimpleExplorer")
        let code = try FileManager.default.contentsOfDirectory(at: sources, includingPropertiesForKeys: nil)
            .map { try String(contentsOf: $0, encoding: .utf8) }.joined()
        let used = Set(matches(#"\bL\("([^"]+)""#, code, group: 1))
        XCTAssertGreaterThan(used.count, 100)
        let langs = try languages()
        XCTAssertGreaterThanOrEqual(langs.count, 2)
        for lang in langs {
            let name = lang.lastPathComponent
            let strings = try XCTUnwrap(dictionary(lang, "Localizable.strings") as? [String: String])
            let plurals = try dictionary(lang, "Localizable.stringsdict")
            let keys = Set(strings.keys).union(plurals.keys)
            XCTAssertEqual(used.subtracting(keys), [], "\(name): por traduzir")
            XCTAssertEqual(keys.subtracting(used), [], "\(name): já não são usadas")
            for (key, value) in strings {
                XCTAssertFalse(value.isEmpty, "\(name): \(key)")
                let spec = #"%(\d+\$)?(@|ld)"#
                XCTAssertEqual(matches(spec, key).sorted(), matches(spec, value).sorted(), "\(name): \(key)")
            }
        }
    }

    func testPluralsAndArguments() throws {
        defer { Localization.bundle = .main }
        Localization.bundle = try XCTUnwrap(Bundle(url: root.appendingPathComponent("Resources/pt-PT.lproj")))
        XCTAssertEqual(L("%ld items", 1), "1 item")
        XCTAssertEqual(L("%ld items", 4), "4 itens")
        XCTAssertEqual(L("%1$@ free of %2$@", "1 GB", "2 GB"), "1 GB livres de 2 GB")
        XCTAssertEqual(L("New folder"), "Nova pasta")
        Localization.bundle = try XCTUnwrap(Bundle(url: root.appendingPathComponent("Resources/en.lproj")))
        XCTAssertEqual(L("%ld files", 1), "1 file")
        XCTAssertEqual(L("%ld files", 3), "3 files")
    }
}

import AppKit
import XCTest
@testable import SimpleExplorer

/// Percorre a janela real (sem a mostrar): teclado, mudança de nome, cópia, corte, lixo e menus.
@MainActor
final class WindowTests: XCTestCase {
    private var dir: URL!
    private var c: WindowController!
    private var b: Browser { c.tabs.current }

    override func setUp() async throws {
        dir = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("se-ui-\(UUID().uuidString)").plain
        for d in ["Projeto A", "Projeto B"] {
            try FileManager.default.createDirectory(at: dir.appendingPathComponent(d), withIntermediateDirectories: true)
        }
        try "ola".write(to: dir.appendingPathComponent("nota.txt"), atomically: true, encoding: .utf8)
        Actions.pasteboard = NSPasteboard(name: .init("se-test-\(UUID().uuidString)"))
        c = WindowController(url: dir)
        b.viewMode = .details
        await until("lista carregada") { self.table?.numberOfRows == 3 }
    }

    override func tearDown() async throws {
        c.close()
        Actions.pasteboard.releaseGlobally()
        try? FileManager.default.removeItem(at: dir)
    }

    private var table: ExplorerTable? { b.contentView as? ExplorerTable }

    private func until(_ what: String, _ ok: () -> Bool) async {
        for _ in 0..<150 {
            c.window?.contentView?.layoutSubtreeIfNeeded()
            if ok() { return }
            try? await Task.sleep(for: .milliseconds(20))
        }
        XCTFail("tempo esgotado: \(what)")
    }
    private func exists(_ path: String) -> Bool { FileOps.exists(dir.appendingPathComponent(path)) }
    private func select(_ name: String) async {
        await until("\(name) na lista") { self.b.items.contains { $0.name == name } }
        b.selection = [dir.appendingPathComponent(name).plain]
        await until("\(name) selecionado") { self.table?.selectedRowIndexes.count == 1 }
    }
    private func key(_ scalar: Int, _ code: UInt16, _ flags: NSEvent.ModifierFlags = []) {
        let s = String(UnicodeScalar(scalar)!)
        table?.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                                              windowNumber: c.window!.windowNumber, context: nil, characters: s,
                                              charactersIgnoringModifiers: s, isARepeat: false, keyCode: code)!)
    }
    private func typeName(_ name: String) async {
        await until("campo de nome ativo") { self.c.window?.firstResponder is NSTextView }
        let editor = c.window!.firstResponder as! NSTextView
        editor.insertText(name, replacementRange: editor.selectedRange())
        editor.insertNewline(nil)
    }

    func testNewFolderEnterAndBack() async {
        c.newFolder(nil)
        await typeName("Teste")
        await until("pasta com nome") { self.exists("Teste") && !self.exists("Nova pasta") }
        await select("Teste")
        key(13, 36)
        XCTAssertEqual(b.url.lastPathComponent, "Teste")
        key(127, 51)
        XCTAssertEqual(b.url, dir)
    }

    func testRenameKeepsExtensionAndUndo() async {
        await select("nota.txt")
        key(NSF2FunctionKey, 120)
        await typeName("lista")
        await until("nome mudado") { self.exists("lista.txt") }
        await until("foco devolvido") { self.c.window?.firstResponder === self.table }
        c.performUndo(nil)
        XCTAssertTrue(exists("nota.txt"))
    }

    func testEscapeCancelsRename() async {
        await select("nota.txt")
        key(NSF2FunctionKey, 120)
        await until("campo de nome ativo") { self.c.window?.firstResponder is NSTextView }
        let editor = c.window!.firstResponder as! NSTextView
        editor.insertText("outro", replacementRange: editor.selectedRange())
        editor.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        await until("foco devolvido") { self.c.window?.firstResponder === self.table }
        XCTAssertTrue(exists("nota.txt"))
        XCTAssertFalse(exists("outro.txt"))
    }

    func testCopyPasteUndo() async {
        await select("nota.txt")
        c.copy(nil)
        c.paste(nil)
        await until("cópia criada") { self.exists("nota - Cópia.txt") && self.b.selection.first?.lastPathComponent == "nota - Cópia.txt" }
        c.performUndo(nil)
        XCTAssertFalse(exists("nota - Cópia.txt"))
    }

    func testCutPasteUndo() async {
        await select("nota.txt")
        c.cut(nil)
        b.navigate(to: dir.appendingPathComponent("Projeto A"))
        c.paste(nil)
        await until("movido") { self.exists("Projeto A/nota.txt") && self.b.items.count == 1 }
        XCTAssertFalse(exists("nota.txt"))
        c.performUndo(nil)
        XCTAssertTrue(exists("nota.txt"))
    }

    func testTrashAndUndo() async {
        await select("nota.txt")
        key(127, 51, .command)
        await until("eliminado") { !self.exists("nota.txt") && self.b.items.count == 2 }
        c.performUndo(nil)
        XCTAssertTrue(exists("nota.txt"))
    }

    func testEditingAddressDoesNotSelectFiles() async {
        c.editAddress(nil)
        await until("endereço em edição") { self.c.window?.firstResponder is NSTextView }
        let editor = c.window!.firstResponder as! NSTextView
        XCTAssertEqual(editor.string, dir.path)
        XCTAssertEqual(editor.selectedRange().length, (dir.path as NSString).length)
        XCTAssertTrue(b.selection.isEmpty)
        b.editingAddress = false
        c.copyPath(nil)
        XCTAssertEqual(Actions.pasteboard.string(forType: .string), dir.path)
    }

    func testColumnsFit() async {
        await until("colunas visíveis") {
            guard let t = self.table, let clip = t.enclosingScrollView?.contentView else { return false }
            return t.rect(ofColumn: t.numberOfColumns - 1).maxX <= clip.bounds.width + 1
        }
    }

    func testVSCodeInEveryContextMenu() async {
        func titles() -> [String] { ContextMenu.make(for: b).items.map(\.title) }
        XCTAssertTrue(titles().contains("Open with VS Code"))
        for name in ["Projeto A", "nota.txt"] {
            await select(name)
            XCTAssertTrue(titles().contains("Open with VS Code"), name)
        }
    }

    func testSearchAndIconView() async {
        b.setSearch("projeto")
        await until("resultados") { self.b.items.count == 2 }
        b.setSearch("")
        await until("lista completa") { self.b.items.count == 3 }
        c.showIcons(nil)
        await until("grelha") { (self.b.contentView as? ExplorerGrid)?.numberOfItems(inSection: 0) == 3 }
        c.showDetails(nil)
    }

    /// Abre mesmo o VS Code, por isso só corre a pedido: OPEN_IN_VSCODE=/caminho/da/pasta swift test
    func testContextMenuReallyOpensVSCode() async throws {
        guard let path = ProcessInfo.processInfo.environment["OPEN_IN_VSCODE"] else { throw XCTSkip("OPEN_IN_VSCODE não definido") }
        let folder = URL(fileURLWithPath: path).plain
        b.navigate(to: folder.deletingLastPathComponent(), select: folder)
        await until("pasta selecionada") { self.b.selectedItems.map(\.url) == [folder] }
        let menu = ContextMenu.make(for: b)
        menu.performActionForItem(at: menu.indexOfItem(withTitle: "Open with VS Code"))
        try await Task.sleep(for: .seconds(2))
    }
}

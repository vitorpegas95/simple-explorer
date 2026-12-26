import AppKit

/// Operações pedidas pelo utilizador, partilhadas pelos menus, atalhos e barra de comandos.
@MainActor
enum Actions {
    // MARK: Área de transferência (compatível com o Finder)

    /// Substituível nos testes, para não mexer na área de transferência real.
    static var pasteboard = NSPasteboard.general
    private static var cutCount = -1
    private static var cutURLs: Set<URL> = []
    private static var undoStack: [[UndoStep]] = []

    static func isCut(_ url: URL) -> Bool {
        cutCount == pasteboard.changeCount && cutURLs.contains(url)
    }

    static func copy(_ b: Browser, cut: Bool) {
        let urls = b.selectedItems.map(\.url)
        guard !urls.isEmpty else { return }
        let pb = pasteboard
        pb.clearContents()
        pb.writeObjects(urls as [NSURL])
        cutCount = cut ? pb.changeCount : -1
        cutURLs = cut ? Set(urls) : []
        (b.contentView as? NSTableView)?.reloadVisible()
        (b.contentView as? NSCollectionView)?.reloadVisible()
    }

    static func copyText(_ text: String) {
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    static func copyPaths(_ urls: [URL]) { copyText(urls.map(\.path).joined(separator: "\n")) }

    static func fileURLs(_ pb: NSPasteboard) -> [URL] {
        pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }

    static var canPaste: Bool {
        pasteboard.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
    }

    static func paste(_ b: Browser) {
        let urls = fileURLs(pasteboard)
        guard !urls.isEmpty else { return }
        let move = cutCount == pasteboard.changeCount
        if move {
            cutCount = -1
            cutURLs = []
            pasteboard.clearContents()
        }
        transfer(urls, to: b.url, move: move, in: b)
    }

    static func transfer(_ urls: [URL], to folder: URL, move: Bool, in b: Browser) {
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                var forAll: ConflictChoice?
                return FileOps.transfer(urls, to: folder, move: move) { target in
                    if let forAll { return forAll }
                    let (choice, all) = DispatchQueue.main.sync {
                        MainActor.assumeIsolated { askConflict(target, many: urls.count > 1) }
                    }
                    if all { forAll = choice }
                    return choice
                }
            }.value
            finish(result, title: move ? "Alguns itens não foram movidos" : "Alguns itens não foram copiados")
            if b.url == folder.plain { b.reveal(result.created) } else { b.reload() }
        }
    }

    private static func askConflict(_ target: URL, many: Bool) -> (ConflictChoice, Bool) {
        let alert = NSAlert()
        alert.messageText = "Já existe um item chamado «\(target.lastPathComponent)» no destino."
        alert.informativeText = "Se substituir, o item existente vai para o Lixo."
        alert.addButton(withTitle: "Manter ambos")
        alert.addButton(withTitle: "Substituir")
        alert.addButton(withTitle: "Ignorar").keyEquivalent = "\u{1b}"
        alert.showsSuppressionButton = many
        alert.suppressionButton?.title = "Fazer o mesmo para todos os conflitos"
        let choice: ConflictChoice = switch alert.runModal() {
        case .alertFirstButtonReturn: .keepBoth
        case .alertSecondButtonReturn: .replace
        default: .skip
        }
        return (choice, alert.suppressionButton?.state == .on)
    }

    private static func finish(_ result: TransferResult, title: String) {
        if !result.undo.isEmpty { undoStack.append(result.undo) }
        if !result.errors.isEmpty { fail(title, result.errors.prefix(8).joined(separator: "\n")) }
    }

    static func fail(_ title: String, _ detail: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = detail
        alert.runModal()
    }

    // MARK: Ficheiros

    static var canUndo: Bool { !undoStack.isEmpty }

    static func undo(_ b: Browser) {
        guard let steps = undoStack.popLast() else { return }
        let errors = FileOps.undo(steps)
        if !errors.isEmpty { fail("Não foi possível desfazer tudo", errors.joined(separator: "\n")) }
        b.reload()
    }

    static func trash(_ b: Browser) {
        let urls = b.selectedItems.map(\.url)
        guard !urls.isEmpty else { return }
        Task {
            let result = await Task.detached { FileOps.trash(urls) }.value
            finish(result, title: "Alguns itens não foram eliminados")
            b.reload()
        }
    }

    static func rename(_ url: URL, to name: String, in b: Browser) {
        guard name != url.lastPathComponent else { return }
        do {
            let new = try FileOps.rename(url, to: name)
            undoStack.append([.moveBack(from: new, to: url)])
            b.reveal([new])
        } catch {
            fail("Não foi possível mudar o nome", error.localizedDescription)
            b.reload()
        }
    }

    static func create(folder: Bool, in b: Browser) {
        do {
            // Durante uma pesquisa o novo item não apareceria nos resultados.
            if b.isSearching { b.navigate(to: b.url) }
            let url = try folder ? FileOps.newFolder(in: b.url) : FileOps.newFile(in: b.url)
            undoStack.append([.trashCreated(url)])
            b.reveal([url], rename: true)
        } catch { fail("Não foi possível criar o item", error.localizedDescription) }
    }

    static func zip(_ b: Browser) {
        let urls = b.selectedItems.map(\.url)
        Task {
            do {
                let url = try await Task.detached { try FileOps.zip(urls) }.value
                undoStack.append([.trashCreated(url)])
                b.reveal([url])
            } catch { fail("Não foi possível comprimir", error.localizedDescription) }
        }
    }

    // MARK: Abrir

    static func open(_ b: Browser) {
        let items = b.selectedItems
        if items.count == 1, items[0].isFolder { return b.navigate(to: items[0].url) }
        for item in items {
            if item.isFolder { controller(for: b)?.tabs.open(item.url) }
            else if !NSWorkspace.shared.open(item.url) {
                fail("Não foi possível abrir «\(item.name)»", "Não há nenhuma aplicação associada a este tipo de ficheiro.")
            }
        }
    }

    static func controller(for b: Browser) -> WindowController? {
        AppDelegate.shared.windows.first { $0.tabs.all.contains { $0 === b } }
    }

    static func openInVSCode(_ urls: [URL]) {
        openWith(urls, bundleIDs: ["com.microsoft.VSCode", "com.microsoft.VSCodeInsiders"], name: "Visual Studio Code")
    }

    static func openInTerminal(_ url: URL) { openWith([url], bundleIDs: ["com.apple.Terminal"], name: "Terminal") }

    private static func openWith(_ urls: [URL], bundleIDs: [String], name: String) {
        guard let app = bundleIDs.lazy.compactMap({ NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }).first else {
            return fail("O \(name) não está instalado", "Instale a aplicação e tente novamente.")
        }
        open(urls, with: app)
    }

    static func open(_ urls: [URL], with app: URL) {
        NSWorkspace.shared.open(urls, withApplicationAt: app, configuration: .init()) { _, error in
            if let error { DispatchQueue.main.async { fail("Não foi possível abrir", error.localizedDescription) } }
        }
    }

    // MARK: Propriedades

    static func showProperties(_ urls: [URL]) {
        guard let first = urls.first else { return }
        Task {
            let (bytes, count) = await Task.detached { measure(urls) }.value
            let item = FileItem(url: first)
            let created = (try? first.resourceValues(forKeys: [.creationDateKey]))?.creationDate
            var lines = ["Tamanho: \(Format.size(bytes))" + (count > 1 ? " (\(count) ficheiros)" : "")]
            if urls.count == 1 {
                lines = ["Tipo: \(item.kind)", "Localização: \(first.deletingLastPathComponent().path)"] + lines
                    + ["Criado: \(Format.date(created))", "Modificado: \(Format.date(item.modified))"]
            }
            let alert = NSAlert()
            alert.messageText = urls.count == 1 ? Places.displayName(first) : "\(urls.count) itens"
            alert.informativeText = lines.joined(separator: "\n")
            alert.icon = NSWorkspace.shared.icon(forFile: first.path)
            alert.runModal()
        }
    }

    private nonisolated static func measure(_ urls: [URL]) -> (Int64, Int) {
        var bytes: Int64 = 0, count = 0
        func add(_ url: URL) {
            guard let v = try? url.resourceValues(forKeys: [.isRegularFileKey, .totalFileSizeKey]), v.isRegularFile == true else { return }
            bytes += Int64(v.totalFileSize ?? 0)
            count += 1
        }
        for url in urls {
            add(url)
            let walker = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.isRegularFileKey, .totalFileSizeKey])
            while let child = walker?.nextObject() as? URL { add(child) }
        }
        return (bytes, count)
    }
}

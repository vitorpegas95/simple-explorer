import Foundation

enum ConflictChoice { case replace, keepBoth, skip }

struct OpError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// Passo reversível de uma operação de ficheiros.
enum UndoStep: Equatable {
    case moveBack(from: URL, to: URL)
    case trashCreated(URL)
}

struct TransferResult {
    var created: [URL] = []
    var undo: [UndoStep] = []
    var errors: [String] = []
}

enum FileOps {
    static let fm = FileManager.default

    /// Inclui symlinks partidos, que `fileExists` daria como inexistentes.
    static func exists(_ url: URL) -> Bool { (try? fm.attributesOfItem(atPath: url.path)) != nil }

    static func isInside(_ url: URL, _ folder: URL) -> Bool {
        let base = folder.standardizedFileURL.path
        return url.standardizedFileURL.path.hasPrefix(base == "/" ? "/" : base + "/")
    }

    static func samePath(_ a: URL, _ b: URL) -> Bool { a.standardizedFileURL.path == b.standardizedFileURL.path }

    /// "foto.png" → "foto - Cópia.png" → "foto - Cópia (2).png"; sem `copy`: "foto (2).png".
    static func freeName(_ name: String, in folder: URL, copy: Bool, isFolder: Bool = false) -> URL {
        let ns = name as NSString
        let ext = isFolder ? "" : ns.pathExtension
        let base = ext.isEmpty ? name : ns.deletingPathExtension
        let suffix = ext.isEmpty ? "" : "." + ext
        let stem = copy ? L("%@ - Copy", base) : base
        var candidate = folder.appendingPathComponent(stem + suffix)
        var n = 2
        while exists(candidate) {
            candidate = folder.appendingPathComponent("\(stem) (\(n))\(suffix)")
            n += 1
        }
        return candidate
    }

    static func validate(name: String) throws {
        if name.isEmpty || name == "." || name == ".." || name.contains("/") || name.contains(":") {
            throw OpError(message: L("The name can’t be empty or contain “/” or “:”."))
        }
    }

    static func rename(_ url: URL, to name: String) throws -> URL {
        try validate(name: name)
        let target = url.deletingLastPathComponent().appendingPathComponent(name)
        if target.path == url.path { return url }
        // Mudar só maiúsculas/minúsculas aponta para o mesmo ficheiro num volume case-insensitive.
        let caseOnly = target.path.lowercased() == url.path.lowercased()
        if exists(target) && !caseOnly { throw OpError(message: L("This folder already has an item named “%@”.", name)) }
        try fm.moveItem(at: url, to: target)
        return target
    }

    static func newFolder(in folder: URL) throws -> URL {
        let url = freeName(L("New folder"), in: folder, copy: false, isFolder: true)
        try fm.createDirectory(at: url, withIntermediateDirectories: false)
        return url
    }

    static func newFile(in folder: URL) throws -> URL {
        let url = freeName(L("New text document") + ".txt", in: folder, copy: false)
        try Data().write(to: url, options: .withoutOverwriting)
        return url
    }

    static func trash(_ urls: [URL]) -> TransferResult {
        var result = TransferResult()
        for url in urls {
            do {
                var trashed: NSURL?
                try fm.trashItem(at: url, resultingItemURL: &trashed)
                if let trashed { result.undo.append(.moveBack(from: trashed as URL, to: url)) }
            } catch { result.errors.append("\(url.lastPathComponent): \(error.localizedDescription)") }
        }
        return result
    }

    /// Copia ou move. Nada é apagado: ao substituir, o item antigo vai para o Lixo.
    static func transfer(_ sources: [URL], to folder: URL, move: Bool,
                         onConflict: (URL) -> ConflictChoice) -> TransferResult {
        var result = TransferResult()
        for source in sources {
            let name = source.lastPathComponent
            do {
                guard exists(source) else { throw OpError(message: L("the item no longer exists")) }
                if samePath(source, folder) || isInside(folder.resolvingSymlinksInPath(), source.resolvingSymlinksInPath()) {
                    throw OpError(message: L("the destination folder is inside the source folder"))
                }
                let isFolder = FileItem(url: source).isFolder
                var target = folder.appendingPathComponent(name)
                var replaced: URL?
                if samePath(source, target) {
                    if move { continue }
                    target = freeName(name, in: folder, copy: true, isFolder: isFolder)
                } else if exists(target) {
                    switch onConflict(target) {
                    case .skip: continue
                    case .keepBoth: target = freeName(name, in: folder, copy: false, isFolder: isFolder)
                    case .replace:
                        if isInside(source.resolvingSymlinksInPath(), target.resolvingSymlinksInPath()) {
                            throw OpError(message: L("can’t replace the folder that contains the item itself"))
                        }
                        var trashed: NSURL?
                        try fm.trashItem(at: target, resultingItemURL: &trashed)
                        replaced = trashed as URL?
                    }
                }
                do {
                    if move { try fm.moveItem(at: source, to: target) } else { try fm.copyItem(at: source, to: target) }
                } catch {
                    // Repõe o item substituído se a operação falhou.
                    if let replaced, !exists(target) { try? fm.moveItem(at: replaced, to: target) }
                    throw error
                }
                result.created.append(target)
                // Ordem inversa: primeiro tira o novo, depois repõe o antigo.
                if let replaced { result.undo.append(.moveBack(from: replaced, to: target)) }
                result.undo.append(move ? .moveBack(from: target, to: source) : .trashCreated(target))
            } catch { result.errors.append("\(name): \(error.localizedDescription)") }
        }
        return result
    }

    /// Desfaz do último passo para o primeiro. Nunca escreve por cima de um item existente.
    static func undo(_ steps: [UndoStep]) -> [String] {
        var errors: [String] = []
        for step in steps.reversed() {
            do {
                switch step {
                case let .moveBack(from, to):
                    let caseOnly = from.path.lowercased() == to.path.lowercased()
                    if exists(to) && !caseOnly { throw OpError(message: L("an item already exists at the original location")) }
                    try fm.moveItem(at: from, to: to)
                case let .trashCreated(url): try fm.trashItem(at: url, resultingItemURL: nil)
                }
            } catch { errors.append(error.localizedDescription) }
        }
        return errors
    }

    static func zip(_ urls: [URL]) throws -> URL {
        guard let first = urls.first else { throw OpError(message: L("Nothing selected.")) }
        let folder = first.deletingLastPathComponent()
        guard urls.allSatisfy({ samePath($0.deletingLastPathComponent(), folder) }) else {
            throw OpError(message: L("Only items in the same folder can be compressed together."))
        }
        let base = urls.count == 1
            ? (FileItem(url: first).isFolder ? first.lastPathComponent : first.deletingPathExtension().lastPathComponent)
            : folder.lastPathComponent
        let target = freeName(base + ".zip", in: folder, copy: false)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        p.currentDirectoryURL = folder
        // "./" evita que nomes começados por "-" sejam lidos como opções.
        p.arguments = ["-q", "-r", "-y", target.path] + urls.map { "./" + $0.lastPathComponent }
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try p.run()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else {
            throw OpError(message: L("Compression failed (code %ld).", Int(p.terminationStatus)))
        }
        return target
    }

    /// Aceita `~`, aspas, espaços escapados, file:// e caminhos relativos à pasta atual.
    static func parsePath(_ text: String, relativeTo folder: URL) -> URL? {
        var s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.count >= 2, let q = s.first, q == s.last, q == "\"" || q == "'" { s = String(s.dropFirst().dropLast()) }
        if s.isEmpty { return nil }
        if s.hasPrefix("file://") { return URL(string: s).map { URL(fileURLWithPath: $0.path) } }
        func resolve(_ p: String) -> URL {
            let full = (p as NSString).expandingTildeInPath
            return full.hasPrefix("/") ? URL(fileURLWithPath: full).standardizedFileURL
                : folder.appendingPathComponent(full).standardizedFileURL
        }
        let direct = resolve(s)
        if exists(direct) { return direct }
        let unescaped = resolve(s.replacingOccurrences(of: "\\ ", with: " "))
        return exists(unescaped) ? unescaped : nil
    }
}

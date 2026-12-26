import AppKit

/// NSMenuItem com closure.
final class BlockItem: NSMenuItem {
    private let block: () -> Void
    init(_ title: String, _ symbol: String? = nil, enabled: Bool = true, _ block: @escaping () -> Void) {
        self.block = block
        super.init(title: title, action: enabled ? #selector(run) : nil, keyEquivalent: "")
        target = self
        isEnabled = enabled
        if let symbol { image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
    }
    required init(coder: NSCoder) { fatalError() }
    @objc private func run() { block() }
}

@MainActor
enum ContextMenu {
    static func make(for b: Browser) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let items = b.selectedItems
        items.isEmpty ? background(menu, b) : selection(menu, b, items)
        return menu
    }

    private static func selection(_ menu: NSMenu, _ b: Browser, _ items: [FileItem]) {
        let urls = items.map(\.url)
        let single = items.count == 1 ? items[0] : nil
        menu.addItem(BlockItem(L("Open"), "arrow.up.forward.square") { Actions.open(b) })
        if let single, single.isFolder {
            menu.addItem(BlockItem(L("Open in new tab"), "plus.rectangle.on.rectangle") {
                Actions.controller(for: b)?.tabs.open(single.url)
            })
            menu.addItem(BlockItem(L("Open in new window"), "macwindow.badge.plus") { AppDelegate.shared.newWindow(single.url) })
        }
        if let single, !single.isFolder { menu.addItem(openWith(single.url)) }
        menu.addItem(vsCode(urls))
        if let single, single.isFolder {
            menu.addItem(BlockItem(L("Open in Terminal"), "terminal") { Actions.openInTerminal(single.url) })
        }
        menu.addItem(.separator())
        menu.addItem(BlockItem(L("Cut"), "scissors") { Actions.copy(b, cut: true) })
        menu.addItem(BlockItem(L("Copy"), "doc.on.doc") { Actions.copy(b, cut: false) })
        menu.addItem(BlockItem(L("Copy as path"), "link") { Actions.copyPaths(urls) })
        menu.addItem(BlockItem(L("Rename"), "pencil", enabled: single != nil) { b.renameRequest = single?.url })
        menu.addItem(BlockItem(L("Delete"), "trash") { Actions.trash(b) })
        menu.addItem(.separator())
        if let single, single.isFolder {
            let pinned = Places.shared.isPinned(single.url)
            menu.addItem(BlockItem(pinned ? L("Unpin from Quick Access") : L("Pin to Quick Access"), pinned ? "pin.slash" : "pin") {
                Places.shared.togglePin(single.url)
            })
        }
        menu.addItem(BlockItem(L("Compress to ZIP file"), "doc.zipper") { Actions.zip(b) })
        if b.isSearching, let single {
            menu.addItem(BlockItem(L("Open file location"), "folder") {
                b.navigate(to: single.url.deletingLastPathComponent(), select: single.url)
            })
        }
        menu.addItem(BlockItem(L("Show in Finder"), "face.smiling") { NSWorkspace.shared.activateFileViewerSelecting(urls) })
        menu.addItem(.separator())
        menu.addItem(BlockItem(L("Properties"), "info.circle") { Actions.showProperties(urls) })
    }

    private static func background(_ menu: NSMenu, _ b: Browser) {
        menu.addItem(BlockItem(L("New folder"), "folder.badge.plus") { Actions.create(folder: true, in: b) })
        menu.addItem(BlockItem(L("New text document"), "doc.badge.plus") { Actions.create(folder: false, in: b) })
        menu.addItem(.separator())
        menu.addItem(BlockItem(L("Paste"), "doc.on.clipboard", enabled: Actions.canPaste) { Actions.paste(b) })
        menu.addItem(BlockItem(L("Undo"), "arrow.uturn.backward", enabled: Actions.canUndo) { Actions.undo(b) })
        menu.addItem(.separator())
        menu.addItem(vsCode([b.url]))
        menu.addItem(BlockItem(L("Open in Terminal"), "terminal") { Actions.openInTerminal(b.url) })
        menu.addItem(BlockItem(L("Copy as path"), "link") { Actions.copyPaths([b.url]) })
        menu.addItem(.separator())
        menu.addItem(BlockItem(L("Refresh"), "arrow.clockwise") { b.reload() })
        menu.addItem(BlockItem(L("Properties"), "info.circle") { Actions.showProperties([b.url]) })
    }

    private static func vsCode(_ urls: [URL]) -> NSMenuItem {
        let item = BlockItem(L("Open with VS Code")) { Actions.openInVSCode(urls) }
        if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.microsoft.VSCode") { item.image = icon(app) }
        return item
    }

    private static func icon(_ app: URL) -> NSImage {
        let image = NSWorkspace.shared.icon(forFile: app.path)
        image.size = NSSize(width: 16, height: 16)
        return image
    }

    private static func openWith(_ url: URL) -> NSMenuItem {
        let parent = NSMenuItem(title: L("Open with"), action: nil, keyEquivalent: "")
        parent.image = NSImage(systemSymbolName: "square.grid.2x2", accessibilityDescription: nil)
        let menu = NSMenu()
        for app in NSWorkspace.shared.urlsForApplications(toOpen: url).prefix(15) {
            let item = BlockItem(Places.displayName(app)) { Actions.open([url], with: app) }
            item.image = icon(app)
            menu.addItem(item)
        }
        parent.submenu = menu
        parent.isEnabled = !menu.items.isEmpty
        return parent
    }
}

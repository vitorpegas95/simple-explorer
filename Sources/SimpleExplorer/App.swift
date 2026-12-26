import AppKit
import QuickLookUI
import SwiftUI

@main
enum Main {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.delegate = AppDelegate.shared
        app.setActivationPolicy(.regular)
        app.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    static let shared = AppDelegate()
    private(set) var windows: [WindowController] = []

    func applicationWillFinishLaunching(_ n: Notification) { NSApp.mainMenu = MainMenu.make() }

    func applicationDidFinishLaunching(_ n: Notification) {
        if windows.isEmpty { newWindow(Places.home) }
        NSApp.activate()
    }

    func applicationShouldHandleReopen(_ app: NSApplication, hasVisibleWindows visible: Bool) -> Bool {
        if windows.isEmpty { newWindow(Places.home) }
        return true
    }

    /// `open -a "Simple Explorer" pasta`, largar uma pasta no ícone do Dock, "Abrir com".
    func application(_ app: NSApplication, open urls: [URL]) {
        for url in urls where url.isFileURL {
            let folder = FileItem(url: url).isFolder ? url : url.deletingLastPathComponent()
            if let c = (NSApp.keyWindow?.windowController as? WindowController) ?? windows.last {
                c.tabs.open(folder)
                c.window?.makeKeyAndOrderFront(nil)
            } else { newWindow(folder) }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { false }
    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }

    func newWindow(_ url: URL) {
        let c = WindowController(url: url)
        windows.append(c)
        c.showWindow(nil)
        c.window?.makeKeyAndOrderFront(nil)
    }

    func closed(_ c: WindowController) { windows.removeAll { $0 === c } }

    func closeTab(_ b: Browser, in tabs: Tabs) {
        if !tabs.close(b) { windows.first { $0.tabs === tabs }?.window?.close() }
    }

    @objc func newWindow(_ sender: Any?) {
        newWindow((NSApp.keyWindow?.windowController as? WindowController)?.tabs.current.url ?? Places.home)
    }
}

/// Os comandos dos menus chegam aqui pela responder chain; campos de texto respondem primeiro a ⌘C/⌘V/⌘X.
@MainActor
final class WindowController: NSWindowController, NSWindowDelegate, NSMenuItemValidation {
    let tabs: Tabs
    private var browser: Browser { tabs.current }

    init(url: URL) {
        tabs = Tabs(url: url)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1080, height: 680),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.title = "Simple Explorer"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.contentView = NSHostingView(rootView: RootView(tabs: tabs))
        window.setContentSize(NSSize(width: 1080, height: 680))
        super.init(window: window)
        window.delegate = self
        window.center()
        let others = AppDelegate.shared.windows
        if others.isEmpty { window.setFrameAutosaveName("main") }
        else if let last = others.last?.window {
            window.setFrame(last.frame.offsetBy(dx: 24, dy: -24), display: false)
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    func windowWillClose(_ n: Notification) { AppDelegate.shared.closed(self) }

    @objc func newTab(_ s: Any?) { tabs.open(Places.home) }
    @objc func closeTab(_ s: Any?) { AppDelegate.shared.closeTab(browser, in: tabs) }
    @objc func nextTab(_ s: Any?) { tabs.cycle(1) }
    @objc func previousTab(_ s: Any?) { tabs.cycle(-1) }
    @objc func newFolder(_ s: Any?) { Actions.create(folder: true, in: browser) }
    @objc func openSelection(_ s: Any?) { Actions.open(browser) }
    @objc func openVSCode(_ s: Any?) {
        let urls = browser.selectedItems.map(\.url)
        Actions.openInVSCode(urls.isEmpty ? [browser.url] : urls)
    }
    @objc func renameItem(_ s: Any?) { browser.renameRequest = browser.selection.first }
    @objc func trashItems(_ s: Any?) { Actions.trash(browser) }
    @objc func properties(_ s: Any?) {
        let urls = browser.selectedItems.map(\.url)
        Actions.showProperties(urls.isEmpty ? [browser.url] : urls)
    }
    @objc func copy(_ s: Any?) { Actions.copy(browser, cut: false) }
    @objc func cut(_ s: Any?) { Actions.copy(browser, cut: true) }
    @objc func paste(_ s: Any?) { Actions.paste(browser) }
    @objc func copyPath(_ s: Any?) {
        let urls = browser.selectedItems.map(\.url)
        Actions.copyPaths(urls.isEmpty ? [browser.url] : urls)
    }
    @objc func performUndo(_ s: Any?) {
        if let text = window?.firstResponder as? NSTextView { text.undoManager?.undo() } else { Actions.undo(browser) }
    }
    @objc func editAddress(_ s: Any?) { browser.editingAddress = true }
    @objc func focusSearch(_ s: Any?) { NotificationCenter.default.post(name: .focusSearch, object: browser) }
    @objc func refresh(_ s: Any?) { browser.reload() }
    @objc func back(_ s: Any?) { browser.goBack() }
    @objc func forward(_ s: Any?) { browser.goForward() }
    @objc func up(_ s: Any?) { browser.goUp() }
    @objc func goHome(_ s: Any?) { browser.navigate(to: Places.home) }
    @objc func showDetails(_ s: Any?) { browser.viewMode = .details }
    @objc func showIcons(_ s: Any?) { browser.viewMode = .icons }
    @objc func toggleHidden(_ s: Any?) { Places.shared.showHidden.toggle() }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        let count = browser.selection.count
        switch item.action {
        case #selector(copy(_:)), #selector(cut(_:)), #selector(trashItems), #selector(openSelection): return count > 0
        case #selector(renameItem): return count == 1
        case #selector(paste(_:)): return Actions.canPaste
        case #selector(performUndo): return window?.firstResponder is NSTextView || Actions.canUndo
        case #selector(back): return !browser.backStack.isEmpty
        case #selector(forward): return !browser.forwardStack.isEmpty
        case #selector(up): return browser.canGoUp
        case #selector(showDetails): item.state = browser.viewMode == .details ? .on : .off
        case #selector(showIcons): item.state = browser.viewMode == .icons ? .on : .off
        case #selector(toggleHidden): item.state = Places.shared.showHidden ? .on : .off
        default: break
        }
        return true
    }

    // MARK: Quick Look (barra de espaço)

    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool { true }
    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) { panel.dataSource = self }
    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) { panel.dataSource = nil }
}

extension WindowController: @preconcurrency QLPreviewPanelDataSource {
    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { tabs.current.selection.count }
    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        let items = tabs.current.selectedItems
        return items.indices.contains(index) ? items[index].url as NSURL : nil
    }
}

@MainActor
enum MainMenu {
    static func make() -> NSMenu {
        typealias W = WindowController
        let bar = NSMenu()
        func key(_ k: Int) -> String { String(UnicodeScalar(k)!) }

        add(bar, "Simple Explorer", [
            item("Acerca do Simple Explorer", #selector(NSApplication.orderFrontStandardAboutPanel(_:))), .separator(),
            item("Ocultar Simple Explorer", #selector(NSApplication.hide(_:)), "h"),
            item("Ocultar outras", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]), .separator(),
            item("Sair do Simple Explorer", #selector(NSApplication.terminate(_:)), "q"),
        ])
        let newWindow = item("Nova janela", #selector(AppDelegate.newWindow(_:) as (AppDelegate) -> (Any?) -> Void), "n")
        newWindow.target = AppDelegate.shared
        add(bar, "Ficheiro", [
            newWindow,
            item("Novo separador", #selector(W.newTab), "t"),
            item("Nova pasta", #selector(W.newFolder), "n", [.command, .shift]), .separator(),
            item("Abrir", #selector(W.openSelection), "o"),
            item("Open with VS Code", #selector(W.openVSCode), "e", [.command, .shift]),
            item("Mudar o nome", #selector(W.renameItem)),
            item("Eliminar", #selector(W.trashItems)),
            item("Propriedades", #selector(W.properties), "i"), .separator(),
            item("Fechar separador", #selector(W.closeTab), "w"),
            item("Fechar janela", #selector(NSWindow.performClose(_:)), "w", [.command, .shift]),
        ])
        add(bar, "Editar", [
            item("Desfazer", #selector(W.performUndo), "z"), .separator(),
            item("Cortar", #selector(NSText.cut(_:)), "x"),
            item("Copiar", #selector(NSText.copy(_:)), "c"),
            item("Colar", #selector(NSText.paste(_:)), "v"),
            item("Copiar como caminho", #selector(W.copyPath), "c", [.command, .shift]),
            item("Selecionar tudo", #selector(NSText.selectAll(_:)), "a"), .separator(),
            item("Procurar", #selector(W.focusSearch), "f"),
        ])
        add(bar, "Ver", [
            item("Detalhes", #selector(W.showDetails), "1"),
            item("Ícones grandes", #selector(W.showIcons), "2"),
            item("Itens ocultos", #selector(W.toggleHidden), ".", [.command, .shift]), .separator(),
            item("Atualizar", #selector(W.refresh), key(NSF5FunctionKey), []),
        ])
        add(bar, "Ir", [
            item("Retroceder", #selector(W.back), "["),
            item("Avançar", #selector(W.forward), "]"),
            item("Subir um nível", #selector(W.up)),
            item("Pasta pessoal", #selector(W.goHome), "h", [.command, .shift]),
            item("Editar endereço", #selector(W.editAddress), "l"),
        ])
        NSApp.windowsMenu = add(bar, "Janela", [
            item("Minimizar", #selector(NSWindow.performMiniaturize(_:)), "m"),
            item("Zoom", #selector(NSWindow.performZoom(_:))), .separator(),
            item("Separador seguinte", #selector(W.nextTab), "\t", .control),
            item("Separador anterior", #selector(W.previousTab), "\t", [.control, .shift]),
        ])
        return bar
    }

    private static func item(_ title: String, _ action: Selector, _ key: String = "",
                             _ mods: NSEvent.ModifierFlags = .command) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
        i.keyEquivalentModifierMask = mods
        return i
    }

    @discardableResult
    private static func add(_ bar: NSMenu, _ title: String, _ items: [NSMenuItem]) -> NSMenu {
        let menu = NSMenu(title: title)
        items.forEach(menu.addItem)
        let holder = NSMenuItem()
        holder.submenu = menu
        bar.addItem(holder)
        return menu
    }
}

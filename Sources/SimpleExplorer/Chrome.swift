import AppKit
import SwiftUI

struct RootView: View {
    @ObservedObject var tabs: Tabs

    var body: some View {
        VStack(spacing: 0) {
            TabStrip(tabs: tabs)
            BrowserView(browser: tabs.current).id(tabs.current.id)
        }
        .ignoresSafeArea()
        .frame(minWidth: 760, minHeight: 420)
    }
}

// MARK: Separadores

private struct TabStrip: View {
    @ObservedObject var tabs: Tabs

    var body: some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(tabs.all) { TabButton(tabs: tabs, browser: $0) }
            IconButton("plus", "Novo separador (⌘T)") { tabs.open(Places.home) }.padding(.bottom, 3)
            Spacer(minLength: 40)
        }
        .padding(.leading, 82)
        .padding(.top, 6)
        .frame(height: 40, alignment: .bottom)
        .background(Color(nsColor: .underPageBackgroundColor).opacity(0.6))
    }
}

private struct TabButton: View {
    @ObservedObject var tabs: Tabs
    @ObservedObject var browser: Browser
    @State private var hover = false

    var body: some View {
        let active = tabs.current === browser
        HStack(spacing: 7) {
            Image(systemName: Places.symbol(browser.url)).foregroundStyle(folderTint(browser.url)).font(.system(size: 12))
            Text(browser.title).font(.system(size: 12)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            Button { AppDelegate.shared.closeTab(browser, in: tabs) } label: {
                Image(systemName: "xmark").font(.system(size: 9, weight: .medium)).frame(width: 18, height: 18).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .opacity(active || hover ? 0.8 : 0)
            .help("Fechar separador (⌘W)")
        }
        .padding(.horizontal, 10)
        .frame(minWidth: 70, maxWidth: 210).frame(height: 33)
        .background(
            UnevenRoundedRectangle(topLeadingRadius: 8, topTrailingRadius: 8)
                .fill(active ? Color(nsColor: .windowBackgroundColor) : .primary.opacity(hover ? 0.07 : 0))
        )
        .contentShape(Rectangle())
        .onTapGesture { tabs.select(browser) }
        .onHover { hover = $0 }
        .help(browser.url.path)
    }
}

// MARK: Conteúdo de um separador

private struct BrowserView: View {
    @ObservedObject var browser: Browser
    @AppStorage("sidebarWidth") private var sidebarWidth = 210.0
    @State private var dragStart: Double?

    var body: some View {
        VStack(spacing: 0) {
            NavigationRow(browser: browser)
            Divider()
            CommandBar(browser: browser)
            Divider()
            HStack(spacing: 0) {
                Sidebar(browser: browser).frame(width: sidebarWidth)
                Divider().overlay(
                    Color.clear.frame(width: 8).contentShape(Rectangle())
                        .onHover { $0 ? NSCursor.resizeLeftRight.push() : NSCursor.pop() }
                        .gesture(DragGesture(coordinateSpace: .global)
                            .onChanged { v in
                                let start = dragStart ?? sidebarWidth
                                dragStart = start
                                sidebarWidth = min(400, max(150, start + v.translation.width))
                            }
                            .onEnded { _ in dragStart = nil })
                ).zIndex(1)
                files
            }
            Divider()
            StatusBar(browser: browser)
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var files: some View {
        ZStack {
            if browser.viewMode == .details { FileListView(browser: browser) } else { FileGridView(browser: browser) }
            if let error = browser.errorMessage {
                VStack(spacing: 10) {
                    Image(systemName: "lock.fill").font(.largeTitle).foregroundStyle(.secondary)
                    Text("Não é possível abrir esta pasta").font(.headline)
                    Text(error).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    HStack {
                        Button("Tentar novamente") { browser.reload() }
                        Button("Permissões de Acesso Total ao Disco…") {
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!)
                        }
                    }
                }.padding(30)
            } else if browser.items.isEmpty && !browser.isLoading {
                Text(browser.isSearching ? "Nenhum item corresponde à pesquisa." : "Esta pasta está vazia.")
                    .foregroundStyle(.secondary).allowsHitTesting(false)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct NavigationRow: View {
    @ObservedObject var browser: Browser

    var body: some View {
        HStack(spacing: 4) {
            IconButton("arrow.left", "Retroceder (⌥←)", enabled: !browser.backStack.isEmpty) { browser.goBack() }
            IconButton("arrow.right", "Avançar (⌥→)", enabled: !browser.forwardStack.isEmpty) { browser.goForward() }
            IconButton("arrow.up", "Subir um nível (⌥↑)", enabled: browser.canGoUp) { browser.goUp() }
            IconButton("arrow.clockwise", "Atualizar (F5)") { browser.reload() }
            AddressBar(browser: browser).padding(.leading, 4)
            SearchField(browser: browser).frame(width: 210)
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
    }
}

private struct FieldBox: ViewModifier {
    var focused = false
    func body(content: Content) -> some View {
        content
            .frame(height: 30)
            .background(RoundedRectangle(cornerRadius: 5).fill(Color(nsColor: .controlBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 5)
                .strokeBorder(focused ? Color.accentColor : .primary.opacity(0.13), lineWidth: focused ? 1.5 : 1))
    }
}

// MARK: Barra de endereço

private struct AddressBar: View {
    @ObservedObject var browser: Browser
    @State private var text = ""
    @State private var invalid = false
    @State private var copied = false
    @FocusState private var focused: Bool

    private var crumbs: [URL] {
        var list = [browser.url]
        // Dentro da pasta pessoal o caminho começa nela, como no Windows.
        while let top = list.first, top.path != "/", top != Places.home { list.insert(top.deletingLastPathComponent().plain, at: 0) }
        return list
    }

    var body: some View {
        HStack(spacing: 0) {
            Image(systemName: Places.symbol(browser.url)).foregroundStyle(folderTint(browser.url)).frame(width: 30)
            if browser.editingAddress { editor } else { breadcrumbs }
            IconButton(copied ? "checkmark" : "doc.on.doc", "Copiar caminho (⇧⌘C)") {
                Actions.copyPaths([browser.url])
                copied = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { copied = false }
            }
        }
        .modifier(FieldBox(focused: browser.editingAddress))
        .contextMenu {
            Button("Copiar endereço") { Actions.copyPaths([browser.url]) }
            Button("Editar endereço") { browser.editingAddress = true }
        }
    }

    private var breadcrumbs: some View {
        GeometryReader { geo in
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 0) {
                        ForEach(crumbs, id: \.self) { url in
                            Crumb(url: url) { browser.navigate(to: $0) }.id(url)
                        }
                        // Clicar no espaço vazio mostra o caminho em texto, já selecionado.
                        Color.clear.frame(minWidth: 24, maxWidth: .infinity).contentShape(Rectangle())
                            .onTapGesture { browser.editingAddress = true }
                    }
                    .frame(minWidth: geo.size.width, minHeight: geo.size.height, alignment: .leading)
                }
                .onAppear { proxy.scrollTo(browser.url, anchor: .trailing) }
                .onChange(of: browser.url) { _, url in proxy.scrollTo(url, anchor: .trailing) }
            }
        }
    }

    private var editor: some View {
        TextField("", text: $text)
            .textFieldStyle(.plain)
            .foregroundStyle(invalid ? .red : .primary)
            .focused($focused)
            .onAppear {
                text = browser.url.path
                invalid = false
                focused = true // ao receber o foco, o campo seleciona o texto todo
            }
            .onChange(of: text) { invalid = false }
            .onSubmit(go)
            .onExitCommand { close() }
            .onChange(of: focused) { _, now in if !now { browser.editingAddress = false } }
    }

    private func close() {
        browser.editingAddress = false
        browser.focusContent()
    }

    private func go() {
        guard let target = FileOps.parsePath(text, relativeTo: browser.url) else {
            invalid = true
            NSSound.beep()
            DispatchQueue.main.async { focused = true }
            return
        }
        // Caminho de um ficheiro: abre a pasta e seleciona-o.
        if FileItem(url: target).isFolder { browser.navigate(to: target) }
        else { browser.navigate(to: target.deletingLastPathComponent(), select: target) }
        close()
    }
}

private struct Crumb: View {
    let url: URL
    let go: (URL) -> Void
    @State private var hover = false
    @State private var hoverArrow = false

    var body: some View {
        HStack(spacing: 0) {
            Button { go(url) } label: {
                Text(Places.displayName(url)).font(.system(size: 13)).lineLimit(1).fixedSize()
                    .padding(.horizontal, 6).frame(height: 24)
                    .background(RoundedRectangle(cornerRadius: 4).fill(.primary.opacity(hover ? 0.09 : 0)))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain).onHover { hover = $0 }.help(url.path)
            Button(action: showChildren) {
                Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary)
                    .frame(width: 18, height: 24)
                    .background(RoundedRectangle(cornerRadius: 4).fill(.primary.opacity(hoverArrow ? 0.09 : 0)))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain).onHover { hoverArrow = $0 }.help("Mostrar subpastas")
        }
    }

    private func showChildren() {
        let menu = NSMenu()
        let items = (try? Listing.contents(of: url, showHidden: Places.shared.showHidden)) ?? []
        for item in Listing.sorted(items.filter(\.isFolder), by: .name, ascending: true) {
            menu.addItem(BlockItem(Places.displayName(item.url), "folder") { go(item.url) })
        }
        if menu.items.isEmpty { menu.addItem(BlockItem("Sem subpastas", enabled: false) {}) }
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }
}

private struct SearchField: View {
    @ObservedObject var browser: Browser
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Procurar em \(browser.title)", text: Binding(get: { browser.searchText }, set: { browser.setSearch($0) }))
                .textFieldStyle(.plain).focused($focused)
                .onSubmit { browser.focusContent() }
                .onExitCommand { browser.setSearch(""); browser.focusContent() }
            if browser.isSearching {
                Button { browser.setSearch("") } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                    .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 9)
        .modifier(FieldBox(focused: focused))
        .onReceive(NotificationCenter.default.publisher(for: .focusSearch, object: browser)) { _ in focused = true }
    }
}

extension Notification.Name { static let focusSearch = Notification.Name("focusSearch") }

// MARK: Barra de comandos

private struct CommandBar: View {
    @ObservedObject var browser: Browser
    @ObservedObject private var places = Places.shared

    var body: some View {
        let any = !browser.selection.isEmpty
        HStack(spacing: 4) {
            Menu {
                Button("Pasta", systemImage: "folder") { Actions.create(folder: true, in: browser) }
                Button("Documento de texto", systemImage: "doc.text") { Actions.create(folder: false, in: browser) }
            } label: { Label("Novo", systemImage: "plus.circle").labelStyle(.titleAndIcon) }
                .menuStyle(.borderlessButton).fixedSize().padding(.horizontal, 6)
            separator
            IconButton("scissors", "Cortar (⌘X)", enabled: any) { Actions.copy(browser, cut: true) }
            IconButton("doc.on.doc", "Copiar (⌘C)", enabled: any) { Actions.copy(browser, cut: false) }
            IconButton("doc.on.clipboard", "Colar (⌘V)") { Actions.paste(browser) }
            IconButton("pencil", "Mudar o nome (F2)", enabled: browser.selection.count == 1) { browser.renameRequest = browser.selection.first }
            IconButton("trash", "Eliminar (⌘⌫)", enabled: any) { Actions.trash(browser) }
            separator
            Menu {
                Picker("Ordenar por", selection: Binding(get: { browser.sortKey }, set: { browser.setSort($0, ascending: browser.ascending) })) {
                    ForEach(SortKey.allCases, id: \.self) { Text($0.title) }
                }.pickerStyle(.inline)
                Picker("Ordem", selection: Binding(get: { browser.ascending }, set: { browser.setSort(browser.sortKey, ascending: $0) })) {
                    Text("Ascendente").tag(true)
                    Text("Descendente").tag(false)
                }.pickerStyle(.inline)
            } label: { Label("Ordenar", systemImage: "arrow.up.arrow.down").labelStyle(.titleAndIcon) }
                .menuStyle(.borderlessButton).fixedSize().padding(.horizontal, 6)
            Menu {
                Picker("Ver", selection: $browser.viewMode) {
                    Label("Detalhes", systemImage: "list.bullet").tag(ViewMode.details)
                    Label("Ícones grandes", systemImage: "square.grid.2x2").tag(ViewMode.icons)
                }.pickerStyle(.inline)
                Toggle("Itens ocultos", isOn: $places.showHidden)
            } label: { Label("Ver", systemImage: "list.bullet.rectangle").labelStyle(.titleAndIcon) }
                .menuStyle(.borderlessButton).fixedSize().padding(.horizontal, 6)
            Spacer()
            Button { Actions.openInVSCode([target]) } label: {
                Label("Open with VS Code", systemImage: "chevron.left.forwardslash.chevron.right").font(.system(size: 12))
            }
            .buttonStyle(.borderless)
            .help("Abrir «\(target.lastPathComponent)» no Visual Studio Code")
        }
        .padding(.horizontal, 10).padding(.vertical, 5)
    }

    /// A pasta selecionada, ou a pasta atual.
    private var target: URL {
        let s = browser.selectedItems
        return s.count == 1 && s[0].isFolder ? s[0].url : browser.url
    }

    private var separator: some View { Divider().frame(height: 18).padding(.horizontal, 4) }
}

// MARK: Barra lateral

private struct Sidebar: View {
    @ObservedObject var browser: Browser
    @ObservedObject private var places = Places.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 1) {
                row(Places.home)
                header("Acesso Rápido")
                ForEach(places.pinned, id: \.self) { row($0, pinned: true) }
                if !places.frequent.isEmpty {
                    header("Mais usadas")
                    ForEach(places.frequent, id: \.self) { row($0, frequent: true) }
                }
                header("Este Mac")
                ForEach(places.volumes) { VolumeRow(volume: $0, active: browser.url == $0.url) { browser.navigate(to: $0) } }
            }
            .padding(8)
        }
        .background(.primary.opacity(0.025))
    }

    private func header(_ title: String) -> some View {
        Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
            .padding(.leading, 8).padding(.top, 12).padding(.bottom, 3)
    }

    private func row(_ url: URL, pinned: Bool = false, frequent: Bool = false) -> some View {
        SidebarRow(active: browser.url == url) { browser.navigate(to: url) } label: {
            Image(systemName: Places.symbol(url)).foregroundStyle(folderTint(url)).frame(width: 18)
            Text(Places.displayName(url)).lineLimit(1)
            Spacer(minLength: 0)
            if pinned { Image(systemName: "pin.fill").font(.system(size: 8)).foregroundStyle(.tertiary) }
        }
        .help(url.path)
        .contextMenu {
            Button("Abrir num novo separador") { Actions.controller(for: browser)?.tabs.open(url) }
            Button("Open with VS Code") { Actions.openInVSCode([url]) }
            Button("Copiar como caminho") { Actions.copyPaths([url]) }
            Divider()
            if let i = places.pinned.firstIndex(of: url), pinned {
                Button("Mover para cima") { places.movePin(from: [i], to: i - 1) }.disabled(i == 0)
                Button("Mover para baixo") { places.movePin(from: [i], to: i + 2) }.disabled(i == places.pinned.count - 1)
            }
            if url != Places.home {
                Button(places.isPinned(url) ? "Remover do Acesso Rápido" : "Afixar no Acesso Rápido") { places.togglePin(url) }
            }
            if frequent { Button("Remover das mais usadas") { places.forget(url) } }
        }
    }
}

private struct SidebarRow<Label: View>: View {
    let active: Bool
    let action: () -> Void
    @ViewBuilder let label: Label
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) { label }
                .font(.system(size: 13))
                .padding(.horizontal, 8).padding(.vertical, 5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 5).fill(.primary.opacity(active ? 0.11 : hover ? 0.06 : 0)))
                .overlay(alignment: .leading) {
                    if active { Capsule().fill(Color.accentColor).frame(width: 3, height: 16) }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { hover = $0 }
    }
}

private struct VolumeRow: View {
    let volume: Places.Volume
    let active: Bool
    let go: (URL) -> Void

    var body: some View {
        SidebarRow(active: active) { go(volume.url) } label: {
            Image(systemName: volume.url.path == "/" ? "internaldrive.fill" : "externaldrive.fill").foregroundStyle(.secondary).frame(width: 18)
            VStack(alignment: .leading, spacing: 3) {
                Text(volume.name).lineLimit(1)
                if volume.total > 0 {
                    ProgressView(value: Double(max(0, volume.total - volume.free)), total: Double(volume.total)).controlSize(.mini)
                    Text("\(Format.size(volume.free)) livres de \(Format.size(volume.total))")
                        .font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        }
    }
}

// MARK: Barra de estado e peças comuns

private struct StatusBar: View {
    @ObservedObject var browser: Browser

    var body: some View {
        HStack(spacing: 14) {
            Text(browser.items.count == 1 ? "1 item" : "\(browser.items.count) itens")
            if browser.isSearching && browser.items.count >= Listing.searchLimit { Text("(limite atingido, refine a pesquisa)") }
            if !browser.selection.isEmpty {
                let sizes = browser.selectedItems.compactMap(\.size)
                Text((browser.selection.count == 1 ? "1 selecionado" : "\(browser.selection.count) selecionados")
                    + (sizes.isEmpty ? "" : "  \(Format.size(sizes.reduce(0, +)))"))
            }
            Spacer()
            if browser.isLoading && browser.isSearching { ProgressView().controlSize(.mini) }
            IconButton("list.bullet", "Detalhes", size: 20) { browser.viewMode = .details }
                .opacity(browser.viewMode == .details ? 1 : 0.5)
            IconButton("square.grid.2x2", "Ícones grandes", size: 20) { browser.viewMode = .icons }
                .opacity(browser.viewMode == .icons ? 1 : 0.5)
        }
        .font(.system(size: 11)).foregroundStyle(.secondary)
        .padding(.horizontal, 12).frame(height: 26)
    }
}

private struct IconButton: View {
    let symbol: String, help: String
    var enabled = true
    var size: CGFloat = 28
    let action: () -> Void
    @State private var hover = false

    init(_ symbol: String, _ help: String, enabled: Bool = true, size: CGFloat = 28, _ action: @escaping () -> Void) {
        self.symbol = symbol
        self.help = help
        self.enabled = enabled
        self.size = size
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size * 0.46)).frame(width: size, height: size)
                .background(RoundedRectangle(cornerRadius: 5).fill(.primary.opacity(hover && enabled ? 0.09 : 0)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(!enabled).opacity(enabled ? 1 : 0.35)
        .onHover { hover = $0 }.help(help).accessibilityLabel(help)
    }
}

/// Cores ao estilo dos ícones do Windows 11.
@MainActor
private func folderTint(_ url: URL) -> Color {
    switch Places.symbol(url) {
    case "folder.fill": Color(red: 0.96, green: 0.76, blue: 0.26)
    case "arrow.down.to.line": .green
    case "photo.fill", "menubar.dock.rectangle": .cyan
    case "music.note": .pink
    case "film.fill": .purple
    default: .blue
    }
}

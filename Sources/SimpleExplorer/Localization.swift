import Foundation

enum Localization {
    /// Substituível nos testes, que correm fora da app.
    nonisolated(unsafe) static var bundle = Bundle.main
}

/// Traduz um texto da interface. A chave é o texto em inglês, que também serve de recurso
/// quando falta a tradução. Ver Resources/*.lproj.
func L(_ key: String, _ args: CVarArg...) -> String {
    let text = Localization.bundle.localizedString(forKey: key, value: nil, table: nil)
    return args.isEmpty ? text : String(format: text, locale: .current, arguments: args)
}

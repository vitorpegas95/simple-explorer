# Simple Explorer

Explorador de ficheiros para macOS que funciona como o do Windows 11. Nativo, em Swift (AppKit + SwiftUI), sem dependências.

[English](README.md)

![Janela do Simple Explorer com barra de endereço, Acesso Rápido e lista de ficheiros](docs/screenshot.pt-PT.png)

## Funcionalidades

- **Barra de endereço** com cada pasta clicável, menus de subpastas e caminho editável e copiável.
- **Barra lateral** com pastas afixadas, pastas mais usadas e discos com o espaço livre.
- **Separadores**, vistas de detalhes e de ícones, e pesquisa por nome nas subpastas.
- **Cortar, copiar e colar** ficheiros, compatível com o Finder.
- **Open with VS Code** no menu de contexto da app e, opcionalmente, no do Finder.
- **Eliminar e substituir** enviam para o Lixo, e ⌘Z desfaz.
- **Português e inglês**, conforme a língua do sistema.

## Instalação

Requer macOS 14 ou superior em Apple Silicon. Só foi testado no macOS 27.

1. Descarregue o `.dmg` da [última versão](https://github.com/vitorpegas95/simple-explorer/releases/latest).
2. Abra-o e arraste o **Simple Explorer** para **Aplicações**.
3. Abra a app. O macOS bloqueia-a da primeira vez, porque não está notarizada pela Apple. Vá a **Definições do Sistema → Privacidade e segurança** e clique em **Abrir na mesma**.

Para ter o **Open with VS Code** no Finder, escolha **Simple Explorer → Adicionar «Open with VS Code» ao Finder**. Passa a aparecer em **Ações rápidas** ao clicar com o botão direito num ficheiro ou pasta. Se não aparecer, corra `killall Finder`. Para a remover, apague `~/Library/Services/Open with VS Code.workflow`.

### Compilar a partir do código

Requer Xcode 16 ou superior.

```sh
git clone https://github.com/vitorpegas95/simple-explorer.git
cd simple-explorer
./scripts/install.sh
```

## Traduções

As traduções são bem-vindas e não é preciso saber Swift. Copie `Resources/en.lproj` para uma pasta com o código da língua (por exemplo, `Resources/es.lproj`), traduza os dois ficheiros e abra um pull request. Os detalhes estão no [README em inglês](README.md#translations).

## Atalhos

| Atalho | Ação |
|---|---|
| ⌘L | Editar ou copiar o endereço |
| ⇧⌘C | Copiar como caminho |
| Enter / F2 / ⌘⌫ | Abrir / mudar o nome / eliminar |
| ⌘X ⌘C ⌘V ⌘Z | Cortar, copiar, colar, desfazer |
| ⌥← ou Backspace, ⌥→, ⌥↑ | Retroceder, avançar, subir um nível |
| ⌘T, ⌘W, ⌃Tab | Novo separador, fechar, seguinte |
| ⇧⌘N | Nova pasta |
| ⌘F, F5, Espaço | Procurar, atualizar, pré-visualizar |
| ⇧⌘E | Open with VS Code |
| ⇧⌘. | Mostrar itens ocultos |

## Testes

```sh
swift test
```

Os testes usam pastas temporárias, mas deixam alguns ficheiros pequenos no Lixo.

## Licença

[MIT](LICENSE)

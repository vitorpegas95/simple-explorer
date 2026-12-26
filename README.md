# Simple Explorer

Explorador de ficheiros para macOS que funciona como o do Windows 11. Nativo, em Swift (AppKit + SwiftUI), sem dependências.

*A Windows 11-style file explorer for macOS, written in native Swift. The interface is in European Portuguese.*

![Janela do Simple Explorer com barra de endereço, Acesso Rápido e lista de ficheiros](docs/screenshot.png)

## Funcionalidades

- **Barra de endereço** com cada pasta clicável, menus de subpastas e caminho editável e copiável.
- **Barra lateral** com pastas afixadas, pastas mais usadas e discos com o espaço livre.
- **Separadores**, vistas de detalhes e de ícones, e pesquisa por nome nas subpastas.
- **Cortar, copiar e colar** ficheiros, compatível com o Finder.
- **Open with VS Code** no menu de contexto da app e, opcionalmente, no do Finder.
- **Eliminar e substituir** enviam para o Lixo, e ⌘Z desfaz.

## Instalação

Requisitos: macOS 14 ou superior e Xcode 16 ou superior. Só foi testado em Apple Silicon com macOS 27.

Não há uma versão pronta a descarregar, por isso é preciso compilar:

```sh
git clone https://github.com/vitorpegas95/simple-explorer.git
cd simple-explorer
./scripts/install.sh
```

O script compila a app e instala-a em `/Applications`. Se houver um certificado «Apple Development» no Mac, usa-o para assinar; caso contrário, assina localmente, e o macOS pode voltar a pedir as permissões de acesso às pastas depois de cada compilação.

### Open with VS Code no Finder

```sh
./scripts/install-finder-action.sh
```

A opção aparece ao clicar com o botão direito num ficheiro ou pasta, em **Ações rápidas**. Se não aparecer, corra `killall Finder`. Para a remover, apague `~/Library/Services/Open with VS Code.workflow`.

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

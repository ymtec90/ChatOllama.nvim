# ChatOllama.nvim

![Lua](https://img.shields.io/badge/Made%20with%20Lua-blueviolet.svg?style=for-the-badge&logo=lua)

`ChatOllama` é um plugin para Neovim que permite utilizar a API do Ollama de forma integrada, permitindo gerar respostas em linguagem natural e código a partir de LLMs locais diretamente no seu editor.

Ao utilizar o Ollama, este fork garante **privacidade total**, **custo zero de API** e **funcionalidade offline**. Seu código e prompts nunca saem da sua máquina!

## Funcionalidades

- **Q&A Interativo**: Sessões de perguntas e respostas com modelos locais poderosos através de uma interface intuitiva.
- **Conversas baseadas em Personas**: Explore diferentes perspectivas conversando com personas específicas através de bibliotecas de prompts da comunidade.
- **Assistência na Edição de Código**: Janela de edição interativa alimentada pelo seu LLM local, oferecendo instruções específicas para tarefas de programação.
- **Completar Código**: Sugestões de código geradas localmente baseadas no contexto e padrões de programação.
- **Ações Customizáveis**: Execute ações como correção gramatical, tradução, geração de docstrings, adição de testes, otimização, correção de bugs e explicação de código. Você pode definir suas próprias ações via JSON.
- **Renderização Rica de Mensagens**: Blocos de código estilizados, markdown (negrito, itálico, listas), destaque de diff e indicadores de remetente.
- **Referências de Contexto Inline**: Use `@` para adicionar contexto de definições LSP ou arquivos do projeto diretamente nos seus prompts.

## Instalação

- Certifique-se de ter o `curl` instalado.
- Certifique-se de ter o [Ollama](https://ollama.com/) instalado e rodando localmente.

### Usando [lazy.nvim](https://github.com/folke/lazy.nvim):

```lua
-- Lazy
{
  "ymtec90/ChatOllama.nvim",
    event = "VeryLazy",
    config = function()
      require("chatollama").setup()
    end,
    dependencies = {
      "MunifTanjim/nui.nvim",
      "nvim-lua/plenary.nvim",
      "folke/trouble.nvim", -- opcional
      "nvim-telescope/telescope.nvim"
    }
}
```

## Configuração
O `ChatOllama.nvim` já vem configurado para execução local. Você pode customizar o modelo padrão (ex: qwen2.5-coder:7b) no seu setup:

```lua
require("chatollama").setup({
  openai_params = {
    model = "qwen2.5-coder:7b",
    max_tokens = 4095,
    temperature = 0.2,
    top_p = 0.1,
  }
})
```

## Uso
Os comandos mantêm o prefixo original para compatibilidade:

### `ChatOllama`
Abre a janela de chat interativo com o modelo configurado.

### `ChatOllamaEditWithInstructions`
Abre a janela interativa para editar o texto selecionado ou o arquivo inteiro usando o LLM local.

### `ChatOllamaRun [ação]`
Executa ações específicas. Exemplos:

`ChatOllamaRun add_tests`: Adiciona testes unitários ao código selecionado.

`ChatOllamaRun explain_code`: Explica o funcionamento do código.

`ChatOllamaRun fix_bugs`: Tenta encontrar e corrigir erros no trecho selecionado.

## Atalhos na Janela Interativa
`<C-Enter> / <Enter>`: Enviar prompt

`q`: Fechar janela

`<C-c>`: Interromper geração

`]c / [c`: Navegar entre blocos de código

`y`: Copiar bloco de código sob o cursor

## Mapeamentos Sugeridos (WhichKey)
```lua
local ChatOllama = require("chatollama")
wk.register({
    c = {
        name = "ChatOllama",
        c = { "<cmd>ChatOllama<CR>", "Chat" },
        e = { "<cmd>ChatOllamaEditWithInstruction<CR>", "Editar com Instrução", mode = { "n", "v" } },
        a = { "<cmd>ChatOllamaRun add_tests<CR>", "Adicionar Testes", mode = { "n", "v" } },
        f = { "<cmd>ChatOllamaRun fix_bugs<CR>", "Corrigir Bugs", mode = { "n", "v" } },
        x = { "<cmd>ChatOllamaRun explain_code<CR>", "Explicar Código", mode = { "n", "v" } },
    },
}, { prefix = "<leader>" })
```
## 🗺️ Roadmap v2.0 (Tracking)

O `ChatOllama.nvim` está passando por uma refatoração arquitetural para a **v2.0** ([PRD completo](docs/PRD.md)), com foco em:

- **Zero dependências obrigatórias** para Neovim `>= 0.10` (remoção de `nui.nvim`, `plenary.nvim` e `telescope.nvim`).
- **Operação 100% offline-first** (fim do fetch remoto de prompts).
- **Harness & Code Agent de baixo footprint** otimizado para modelos edge da **Liquid AI** (`LFM3`, `d1`, `LFM2.5-encoder`, `LFM2.5-embedding`).
- **Preset dedicado para dispositivos de entrada** (`edge_8gb` / `hackintosh_i5_7300u_8gb`, calibrado para Hackintosh macOS Sequoia · Intel Core `i5-7300U` 2C/4T 15W · 8 GB RAM).
- **Orquestração multi-agente** documentada no dev-kit [chatollama-v2](.agents/plugins/chatollama-v2/README.md).

### Progresso das Fases

| Fase | Escopo Principal | Status |
| :--- | :--- | :--- |
| **Especificação** | PRD v2.0 ([docs/PRD.md](docs/PRD.md)) + Dev-kit de agentes e skills ([chatollama-v2](.agents/plugins/chatollama-v2/README.md)) | ✅ Concluído |
| **Fase 0** | Higiene do repositório (`Icon\r`), `ci.yml` (`StyLua`, `Selene`, `LuaLS`, `mini.test`) e `release.yml` (`Release Please` + `panvimdoc`) | ⏳ Pendente |
| **Fase 1** | Schema `config.lua` v2, preset `edge_8gb` (`hackintosh_i5_7300u_8gb`), `:checkhealth chatollama` e provedor Ollama nativo via `vim.system()` | ⏳ Pendente |
| **Fase 2** | Templates embutidos Markdown + YAML frontmatter em 3 camadas (`builtin`/`user`/`project`), migração de `actions.json`, copy-on-write e hot-reload | ⏳ Pendente |
| **Fase 3** | UI nativa zero dependências (sidebar Markdown, diff inline com extmarks + undo nativo, winbar de telemetria, `vim.ui.select`) e `:ChatOllama <subcmd>` | ⏳ Pendente |
| **Fase 4** | Harness & Code Agent (`max_steps = 5`), 6 tools MVP, política de segurança em 3 níveis e `Context Budget` | ⏳ Pendente |
| **Fase 5** | `LFM2.5-embedding` sob demanda, adaptador `d1`/`LFM2.5-encoder` (Níveis A/B/C), shims `vim.deprecate()`, `doc/chatollama.txt` e release `v2.0.0` | ⏳ Pendente |

### Checklist Detalhado

- [x] **Especificação:** Elaborar o PRD completo da refatoração v2.0 em [`docs/PRD.md`](docs/PRD.md)
- [x] **Especificação:** Desdobrar o PRD em agentes especialistas, skills e regras no plugin [`.agents/plugins/chatollama-v2/`](.agents/plugins/chatollama-v2/README.md)
- [ ] **Fase 0 — Fundação, Higiene & CI/CD:** Limpeza de arquivos residuais (`Icon\r`), `.github/workflows/ci.yml` (`StyLua`, `Selene`, `LuaLS`, `repo-hygiene`, matriz `mini.test` Linux/macOS × Neovim `stable`/`nightly`) e `.github/workflows/release.yml` (`Release Please` + `panvimdoc`)
- [ ] **Fase 1 — Core, Presets Edge & Provedor Ollama Nativo:** `config.lua` v2, preset `edge_8gb` (`hackintosh_i5_7300u_8gb`), `:checkhealth chatollama` e API nativa do Ollama via `vim.system()` com `keep_alive = 0`
- [ ] **Fase 2 — Templates de Prompts Embutidos & CRUD no Neovim:** Parser YAML frontmatter em Lua puro, store em 3 camadas (`builtin`/`user`/`project`), migração das 15 ações de `actions.json` + novos templates agent/edge, copy-on-write e hot-reload `BufWritePost`
- [ ] **Fase 3 — Interface Nativa Zero Dependências:** Sidebar Markdown docked/float, diff inline com extmarks + undo nativo, winbar de telemetria local, `vim.ui.select`, comando `:ChatOllama <subcmd>` e remoção de `nui.nvim`/`plenary.nvim`/`telescope.nvim`
- [ ] **Fase 4 — Harness & Code Agent de Baixo Footprint:** Loop agêntico (`max_steps = 5`), 6 tools MVP (`read_file`, `search_grep`, `list_files`, `diagnostics_lsp`, `edit_buffer_diff`, `run_shell`), política de segurança em 3 níveis e `Context Budget`
- [ ] **Fase 5 — Orquestração Liquid AI & Release `v2.0.0`:** `LFM2.5-embedding` sob demanda, adaptador `d1`/`LFM2.5-encoder` com fallback Níveis A/B/C, shims `vim.deprecate()`, `doc/chatollama.txt` e tag `v2.0.0`

## 💖 Créditos e Agradecimentos

Este projeto é um fork direto do incrível [ChatGPT.nvim](https://github.com/jackMort/ChatGPT.nvim), criado por [jackMort](https://github.com/jackMort). 

Toda a fundação da interface de usuário (UI), renderização de markdown, mapeamentos de teclas e a arquitetura central do plugin são méritos do projeto original. O **ChatOllama.nvim** nasceu com o propósito de adaptar essa excelente base para um ecossistema 100% local, focado em privacidade e custo zero, utilizando o [Ollama](https://ollama.com/).

Se você gosta da experiência de uso deste plugin, por favor, considere dar uma estrela (⭐) no [repositório original](https://github.com/jackMort/ChatGPT.nvim) e apoiar o criador!

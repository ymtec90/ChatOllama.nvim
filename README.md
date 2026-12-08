# ChatOllama.nvim

![Lua](https://img.shields.io/badge/Made%20with%20Lua-blueviolet.svg?style=for-the-badge&logo=lua)

`ChatOllama.nvim` é um plugin modular e **harness de baixo footprint para Neovim (`>= 0.10`)** integrado nativamente à API local do [Ollama](https://ollama.com/) e calibrado para modelos edge da **Liquid AI** (`LFM3`, `LFM2.5-embedding`, `d1` / `LFM2.5-encoder`).

Operação **100% offline-first**, **zero dependências obrigatórias** (`vim.system()`, `vim.ui.*`, extmarks nativos e Markdown) e presets dedicados para máquinas de entrada (como Hackintosh macOS Sequoia · Intel Core `i5-7300U` · 8 GB RAM).

## Funcionalidades

- **Interface Nativa Zero Dependências**: Sidebar Markdown docked à direita (alternável com `gl` para float 80%×80%), winbar de telemetria local (`tok/s`, contexto, preset e modelo) e blocos colapsáveis.
- **Diff Inline com Extmarks & Undo Nativo**: Preview de edições diretamente sobre o buffer (`a`/`A`/`r`/`d`/`e`/`]h`/`[h`) preservando o undo atômico (`u`) via `nvim_buf_set_lines`.
- **Templates Embutidos em Markdown + YAML**: Catálogo 100% offline em 3 camadas (`builtin` → `stdpath("config")/chatollama/prompts/` → `.chatollama/prompts/` opt-in) com copy-on-write, CRUD in-editor e hot-reload ao salvar (`BufWritePost`).
- **API Nativa do Ollama + Presets Edge**: Streaming NDJSON via `vim.system()` (`/api/chat`, `/api/tags`, `/api/ps`, `/api/show`), política `single_active` com `keep_alive = 0` e preset `edge_8gb` (`hackintosh_i5_7300u_8gb`).
- **Diagnóstico de Hardware & Saúde**: `:checkhealth chatollama` reporta núcleos físicos, RAM/swap disponíveis, variáveis recomendadas do Ollama e aderência ao `ram_budget_mb`.
- **Pickers Desacoplados**: Usa `vim.ui.select` / `vim.ui.input` nativos por padrão, com adaptadores opcionais para `snacks.picker`, `fzf-lua` e `telescope.nvim`.

## Requisitos & Instalação

- Neovim `>= 0.10.0`
- `curl` no `PATH`
- [Ollama](https://ollama.com/) instalado e rodando localmente (ex.: `ollama pull lfm3:1.7b-q4_K_M`)

### Usando [lazy.nvim](https://github.com/folke/lazy.nvim)

```lua
{
  "ymtec90/ChatOllama.nvim",
  cmd = { "ChatOllama" },
  config = function()
    require("chatollama").setup({
      preset = "edge_8gb", -- alias: "hackintosh_i5_7300u_8gb"
    })
  end,
}
```

## Configuração

```lua
require("chatollama").setup({
  preset = "edge_8gb", -- "edge_8gb" | "hackintosh_i5_7300u_8gb" | "balanced_16gb" | "custom"
  low_power = false,   -- reduz num_ctx para 2048 no edge_8gb quando true

  models = {
    chat = { model = "lfm3:1.7b-q4_K_M", temperature = 0.2 },
    edit = { model = "lfm3:1.7b-q4_K_M", temperature = 0.1 },
    agent = { model = "lfm3:1.7b-q4_K_M", temperature = 0.15 },
    embed = { model = "lfm2.5-embedding:350m", enabled = false },
    router = { model = "d1-omni:600m", enabled = false },
  },

  prompts = {
    enable_project_dir = false, -- opt-in para .chatollama/prompts/
  },

  ui = {
    layout = "sidebar", -- "sidebar" | "float"
    width = 0.42,
    show_winbar = true,
    picker = "auto", -- "auto" | "native" | "snacks" | "fzf-lua" | "telescope"
  },
})
```

> [!NOTE]
> Configurações e comandos v1 (`openai_params`, `openai_edit_params`, `:ChatOllamaRun`, `:ChatOllamaActAs`, `:ChatOllamaEditWithInstructions`, `:ChatOllamaCompleteCode`) seguem ativos como shims temporários com `vim.deprecate()` durante o ciclo `v2.0` (remoção planejada na `v2.1`).

## Uso

Todos os fluxos convergem no comando unificado `:ChatOllama` (com autocompletar contextual):

- `:ChatOllama` / `:ChatOllama chat [prompt]`: Abre/alterna a sidebar Markdown ou envia uma mensagem direta.
- `:ChatOllama agent [prompt]`: Inicia a sidebar em modo agent.
- `:[range]ChatOllama edit [instrução]`: Abre preview de diff inline sobre a seleção ou buffer atual.
- `:[range]ChatOllama run [template_id] [args]`: Executa um template embutido/customizado (ex.: `add_tests`, `fix_bugs`, `explain_code`, `code_readability_analysis`).
- `:ChatOllama prompt <list|new|edit|clone|reset|delete>`: Gerencia e edita templates Markdown no Neovim com copy-on-write.
- `:ChatOllama preset [nome]`: Alterna o preset ativo em runtime.
- `:ChatOllama models`: Seleciona o modelo ativo via `/api/tags` indicando residentes via `/api/ps`.
- `:ChatOllama status`: Mostra preset, política de memória, `num_ctx`, `ram_budget_mb`, fallback e último `tok/s`.
- `:ChatOllama stop`: Interrompe a geração em curso e descarrega o modelo ativo (`keep_alive = 0`).
- `:checkhealth chatollama`: Verifica hardware, ambiente Ollama e modelos instalados.

## Atalhos

### Sidebar (`chat_buf` & `input_buf`)
- `<C-s>` (Normal/Insert) ou `<CR>` (Normal no input): Enviar prompt (suporta `/clear`, `/stop`, `/agent`, `/chat`, `/preset [nome]` e `<C-Space>` para completar `@refs`/`/comandos`)
- `<C-p>` / `<C-n>` (Insert no input): Navegar no histórico de prompts
- `gl`: Alternar layout sidebar ↔ float
- `gc`: Limpar conversa
- `<C-c>`: Interromper geração ativa
- `q`: Fechar janelas
- `]c` / `[c` (no buffer de chat): Próximo/anterior bloco de código
- `y` (no buffer de chat): Copiar bloco de código sob o cursor para o registro `+`

### Diff Inline (`ui/diff.lua`)
- `a` / `A`: Aceitar hunk atual / aceitar todos
- `r`: Rejeitar alterações
- `d`: Alternar visualização inline/unified
- `]h` / `[h`: Navegar entre hunks
- `e`: Refinar instrução de edição

### Mapeamentos Sugeridos (WhichKey)

```lua
wk.add({
  { "<leader>c", group = "ChatOllama" },
  { "<leader>cc", "<cmd>ChatOllama chat<CR>", desc = "Chat Sidebar" },
  { "<leader>ce", "<cmd>ChatOllama edit<CR>", desc = "Editar com Instrução", mode = { "n", "v" } },
  { "<leader>cr", "<cmd>ChatOllama run<CR>", desc = "Executar Template", mode = { "n", "v" } },
  { "<leader>cp", "<cmd>ChatOllama prompt list<CR>", desc = "Gerenciar Prompts" },
  { "<leader>cm", "<cmd>ChatOllama models<CR>", desc = "Selecionar Modelo" },
  { "<leader>cs", "<cmd>ChatOllama status<CR>", desc = "Status & Telemetria" },
})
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
| **Fase 0** | Higiene do repositório (`Icon\r`), `ci.yml` (`StyLua`, `Selene`, `LuaLS`, `mini.test`) e `release.yml` (`Release Please` + `panvimdoc`) | ✅ Concluído |
| **Fase 1** | Schema `config.lua` v2, preset `edge_8gb` (`hackintosh_i5_7300u_8gb`), `:checkhealth chatollama` e provedor Ollama nativo via `vim.system()` | ✅ Concluído |
| **Fase 2** | Templates embutidos Markdown + YAML frontmatter em 3 camadas (`builtin`/`user`/`project`), migração de `actions.json`, copy-on-write e hot-reload | ✅ Concluído |
| **Fase 3** | UI nativa zero dependências (sidebar Markdown, diff inline com extmarks + undo nativo, winbar de telemetria, `vim.ui.select`) e `:ChatOllama <subcmd>` | ✅ Concluído |
| **Fase 4** | Harness & Code Agent (`max_steps = 5`), 6 tools MVP, política de segurança em 3 níveis e `Context Budget` | ⏳ Pendente |
| **Fase 5** | `LFM2.5-embedding` sob demanda, adaptador `d1`/`LFM2.5-encoder` (Níveis A/B/C), shims `vim.deprecate()`, `doc/chatollama.txt` e release `v2.0.0` | ⏳ Pendente |

### Checklist Detalhado

- [x] **Especificação:** Elaborar o PRD completo da refatoração v2.0 em [`docs/PRD.md`](docs/PRD.md)
- [x] **Especificação:** Desdobrar o PRD em agentes especialistas, skills e regras no plugin [`.agents/plugins/chatollama-v2/`](.agents/plugins/chatollama-v2/README.md)
- [x] **Fase 0 — Fundação, Higiene & CI/CD:** Limpeza de arquivos residuais (`Icon\r`), `.github/workflows/ci.yml` (`StyLua`, `Selene`, `LuaLS`, `repo-hygiene`, matriz `mini.test` Linux/macOS × Neovim `stable`/`nightly`) e `.github/workflows/release.yml` (`Release Please` + `panvimdoc`)
- [x] **Fase 1 — Core, Presets Edge & Provedor Ollama Nativo:** `config.lua` v2, preset `edge_8gb` (`hackintosh_i5_7300u_8gb`), `:checkhealth chatollama` e API nativa do Ollama via `vim.system()` com `keep_alive = 0`
- [x] **Fase 2 — Templates de Prompts Embutidos & CRUD no Neovim:** Parser YAML frontmatter em Lua puro, store em 3 camadas (`builtin`/`user`/`project`), migração das 15 ações de `actions.json` + novos templates agent/edge, copy-on-write e hot-reload `BufWritePost`
- [x] **Fase 3 — Interface Nativa Zero Dependências:** Sidebar Markdown docked/float, diff inline com extmarks + undo nativo, winbar de telemetria local, `vim.ui.select`, comando `:ChatOllama <subcmd>` e remoção de `nui.nvim`/`plenary.nvim`/`telescope.nvim`
- [ ] **Fase 4 — Harness & Code Agent de Baixo Footprint:** Loop agêntico (`max_steps = 5`), 6 tools MVP (`read_file`, `search_grep`, `list_files`, `diagnostics_lsp`, `edit_buffer_diff`, `run_shell`), política de segurança em 3 níveis e `Context Budget`
- [ ] **Fase 5 — Orquestração Liquid AI & Release `v2.0.0`:** `LFM2.5-embedding` sob demanda, adaptador `d1`/`LFM2.5-encoder` com fallback Níveis A/B/C, shims `vim.deprecate()`, `doc/chatollama.txt` e tag `v2.0.0`

## 💖 Créditos e Agradecimentos

Este projeto é um fork direto do incrível [ChatGPT.nvim](https://github.com/jackMort/ChatGPT.nvim), criado por [jackMort](https://github.com/jackMort). 

Toda a fundação da interface de usuário (UI), renderização de markdown, mapeamentos de teclas e a arquitetura central do plugin são méritos do projeto original. O **ChatOllama.nvim** nasceu com o propósito de adaptar essa excelente base para um ecossistema 100% local, focado em privacidade e custo zero, utilizando o [Ollama](https://ollama.com/).

Se você gosta da experiência de uso deste plugin, por favor, considere dar uma estrela (⭐) no [repositório original](https://github.com/jackMort/ChatGPT.nvim) e apoiar o criador!

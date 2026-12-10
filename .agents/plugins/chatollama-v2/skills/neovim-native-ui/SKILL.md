---
name: neovim-native-ui
description: >-
  Runbook para construir a interface nativa zero-dependências do ChatOllama.nvim v2.x (Neovim >= 0.10): sidebar Markdown, UI do Context Basket, diff inline com extmarks, winbar de telemetria, vim.ui.select, comando unificado :ChatOllama e aliases opt-in.
  Use ao trabalhar nas Fases 3 ou 6 ou ao modificar lua/chatollama/ui/ e commands.lua.
---

# Interface Nativa Zero Dependências (Neovim 0.10+)

Componentes visuais leves e nativos conforme Seções 7 e 9 de `docs/PRD.md`, estendidos na **v2.2.0** com o gerenciador visual do Context Basket, personas ativas, sessão persistente e subcomandos PM/RAG/extensões.

## Restrições Obrigatórias
- **Proibido** importar `nui.*`, `plenary.*` ou exigir `telescope.nvim`.
- **Proibido** usar `nvim_buf_set_option` ou `nvim_win_set_option`; usar `vim.api.nvim_set_option_value(name, val, { buf = ... | win = ... })`.
- Startup do plugin em `plugin/chatollama.lua` e `init.lua:setup()` deve ser lazy (`< 15 ms`), sem carregar `ui/sidebar`, `ui/basket`, `memory` ou `providers`.

## Componentes (`lua/chatollama/ui/`)

1. **`sidebar.lua` — Sidebar de Chat, Persona & Sessão:**
   - Layout padrão: split vertical à direita (`width = 0.42`), alternável via `gl` para janela flutuante centralizada (`80% × 80%`) via `vim.api.nvim_open_win`.
   - Buffer principal com `filetype = "markdown"`, streaming incremental, folds para `Tool Call` / `Tool Output`.
   - Input multilinha com histórico (`<C-p>`/`<C-n>`) e autocomplete (`<C-Space>`) para `@basket`, `@refs`, `@ext`, `/basket`, `/persona`, `/compact`, `/save`, `/clear`, `/stop`, `/agent`, `/chat`, `/preset`.
   - Carrega sessão persistida em `M.open()` (quando `memory.enabled == true`) e salva automaticamente ao concluir turnos (`on_done`), combinando persona ativa + `session_summary` no `system_prompt`.
2. **`basket.lua` — Gerenciador Nativo do Context Basket:**
   - Janela flutuante centralizada (`65% × 45%`, `border = "rounded"`) via `vim.api.nvim_open_win`.
   - Título dinâmico com contagem, tokens estimados vs. orçamento de `num_ctx` e flag `[OVER BUDGET]`.
   - Linhas `<rel_path> │ <lines> lines │ <size> │ ~<tokens> tok`; keymaps `dd`, `a`, `c`, `<CR>`, `q`/`<Esc>`.
3. **`diff.lua` — Preview e Edição Inline:**
   - Diff inline/split com extmarks (`ChatOllamaDiffAdd`, `ChatOllamaDiffDel`), aplicando com `nvim_buf_set_lines` (undo nativo `u`), atalhos `a`/`A`/`r`/`d`/`e`/`]h`/`[h`.
4. **`winbar.lua` — Telemetria Local:**
   - Formato compacto: `[edge_8gb] · @pm_tech_lead · lfm3:1.7b-q4_K_M · ctx 1.4k/4.0k · 11.4 tok/s · RAM ~1.3 GB · basket:3`.
   - Indicar estados transitórios (`[unloading embed -> loading lfm3]`, `[indexing 2/4]`, `[awaiting approval]`).
5. **`picker.lua` — Seleção Desacoplada:**
   - `vim.ui.select` e `vim.ui.input` por padrão, com adapters opcionais via `pcall(require, ...)` para `snacks.picker`, `fzf-lua` e `telescope.nvim`.

## Comando Unificado & Aliases Opt-in (`commands.lua`, `init.lua`)

- Subcomandos core de `:ChatOllama`: `chat`, `agent`, `edit`, `run`, `prompt`, `preset`, `models`, `status`, `stop`, `basket`, `pm`, `persona`, `session`, `rag` (+ subcomandos dinâmicos registrados por extensões, sem permitir sobrescrita dos core).
- Os shims v1 (`openai_params`, `:ChatOllamaRun`, etc.) foram removidos na `v2.1.0`.
- Aliases `:PM*` (`:PMAgent`, `:PMReview`, `:PMAdd`, `:PMBasket`, `:PMProject`, `:PMAction`) existem apenas quando `integrations.pm_agent.legacy_commands = true`.

## Validação
- Testar abertura/fechamento da sidebar, UI do `basket`, aplicação/undo de diffs e completions de `:ChatOllama` em sessão Neovim headless (`nvim --headless --noplugin -u tests/minimal_init.lua`) sem plugins de terceiros.

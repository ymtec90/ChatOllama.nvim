---
name: neovim-native-ui
description: >-
  Runbook para construir a interface nativa zero-dependências do ChatOllama.nvim v2.0 (Neovim >= 0.10): sidebar Markdown, diff inline com extmarks, winbar de telemetria, vim.ui.select, comando unificado :ChatOllama e shims vim.deprecate().
  Use ao trabalhar na Fase 3 ou ao modificar lua/chatollama/ui/ e commands.lua.
---

# Interface Nativa Zero Dependências (Neovim 0.10+)

Substitui `flows/chat/base.lua`, `code_edits.lua` e `flows/chat/tokens.lua` por componentes leves e nativos, conforme as Seções 7 e 9 de `docs/PRD.md`.

## Restrições Obrigatórias
- **Proibido** importar `nui.*`, `plenary.*` ou exigir `telescope.nvim`.
- **Proibido** usar `nvim_buf_set_option` ou `nvim_win_set_option`; usar `vim.api.nvim_set_option_value(name, val, { buf = ... | win = ... })`.
- Startup do plugin em `plugin/chatollama.lua` deve ser lazy (`< 15 ms`), registrando comandos e keymaps mínimos antes de carregar módulos pesados.

## Componentes a Implementar (`lua/chatollama/ui/`)

1. **`sidebar.lua` — Sidebar de Chat & Agent:**
   - Layout padrão: split vertical à direita (`width = 0.42`), alternável via `gl` para janela flutuante centralizada (`80% × 80%`) via `vim.api.nvim_open_win`.
   - Buffer principal com `filetype = "markdown"` (Treesitter/conceal nativo), renderização incremental de streaming sem travar cursor e folds fechados por padrão para blocos de `Tool Call` / `Tool Output`.
   - Caixa de input integrada na base com ajuste automático de altura, histórico (`<C-p>`/`<C-n>`) e completion de `@refs` e `/comandos`.
2. **`diff.lua` — Preview e Edição Inline:**
   - Substitui as 4 janelas de `code_edits.lua` por diff inline/split com extmarks (`ChatOllamaDiffAdd`, `ChatOllamaDiffDel`).
   - Atalhos consistentes: `a` (aceitar hunk/tudo), `r` (rejeitar), `d` (alternar inline/unified), `e` (refinar instrução), `]h`/`[h` (navegar hunks).
   - Aplicar mudanças com `nvim_buf_set_lines` garantindo reversibilidade com `u`.
3. **`winbar.lua` — Telemetria Local:**
   - Exibir formato compacto: `[edge_8gb] · lfm3:1.7b · ctx 1.4k/4.0k · 11.4 tok/s · RAM ~1.3 GB`.
   - Indicar estados transitórios (`[unloading embed -> loading lfm3]`, `[awaiting approval]`).
4. **`picker.lua` — Seleção Desacoplada:**
   - Usar `vim.ui.select` e `vim.ui.input` por padrão.
   - Detectar opcionalmente `snacks.picker`, `fzf-lua` ou `telescope.nvim` via `pcall(require, ...)` quando `ui.picker == "auto"` para habilitar previews ricos sem criar dependência obrigatória.

## Comando Unificado & Shims (`commands.lua`, `init.lua`)

- Registrar `:ChatOllama <subcmd>` (`chat`, `agent`, `edit`, `run`, `prompt`, `preset`, `models`, `status`, `stop`) com autocompletar contextual.
- Manter shims com `vim.deprecate()` por 1 ciclo minor (`v2.0` → `v2.1`) para `openai_params`, `openai_edit_params`, `:ChatOllamaActAs`, `:ChatOllamaRun`, `:ChatOllamaEditWithInstructions` e `:ChatOllamaCompleteCode`.

## Validação
- Testar abertura/fechamento da sidebar e aplicação/undo de diffs em sessão Neovim headless (`nvim --headless -u tests/minimal_init.lua`) sem nenhum plugin de terceiros instalado no `runtimepath`.

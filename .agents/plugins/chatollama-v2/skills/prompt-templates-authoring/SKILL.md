---
name: prompt-templates-authoring
description: >-
  Runbook para implementar o sistema de templates de prompts embutidos em Markdown + YAML frontmatter (3 camadas, copy-on-write, hot-reload BufWritePost) e migrar actions.json no ChatOllama.nvim v2.0.
  Use ao trabalhar na Fase 2 ou ao criar/editar templates em prompts/.
---

# Sistema de Templates de Prompts Embutidos (Offline)

Substitui `lua/chatollama/prompts.lua` (fetch remoto via `curl`) e `lua/chatollama/flows/actions/actions.json` pelo formato unificado descrito na Seção 8 de `docs/PRD.md`.

## 1. Formato Markdown + YAML Frontmatter

Cada arquivo `.md` em `prompts/<categoria>/<id>.md` segue este contrato:

- Campos suportados no frontmatter: `id` (obrigatório, único, snake_case), `title` (obrigatório), `category` (`coding` | `agent` | `diagnostics` | `writing`), `mode` (`chat` | `edit` | `agent`), `strategy` (`display` | `diff_inline` | `append` | `prepend` | `replace` | `quick_fix`), `model_role` (`chat` | `edit` | `agent`), `tools` (lista), `description`, `variables` (lista de objetos `{ name, source, default }`), `params` (`temperature`, `max_output_tokens`).
- Corpo do arquivo: prompt com placeholders `{{input}}`, `{{filetype}}`, `{{diagnostic}}`, `{{diagnostics}}`, `{{selection}}`, `{{file}}`, `{{lang}}`.

## 2. Parser & Store em 3 Camadas

1. **`lua/chatollama/prompts/frontmatter.lua`:** parser YAML minimalista em Lua puro (escalares, listas simples e mapas rasos) sem dependências LuaRocks/C, retornando `{ meta, body }` ou `{ error, line }`.
2. **`lua/chatollama/prompts/store.lua`:** carrega e mescla por `id` na ordem crescente de precedência:
   - Camada 1 (`builtin`, somente leitura): `<plugin_root>/prompts/**/*.md`
   - Camada 2 (`user`, editável): `vim.fn.stdpath("config") .. "/chatollama/prompts/**/*.md"`
   - Camada 3 (`project`, opt-in via `prompts.enable_project_dir = true`): `<workspace_root>/.chatollama/prompts/**/*.md`
3. **Hot-Reload (`BufWritePost`):** autocomando observando diretórios de prompts; ao salvar, revalida o frontmatter (emitindo erros via `vim.diagnostic` no buffer aberto) e atualiza o índice em memória sem reiniciar o Neovim.

## 3. Fluxo CRUD no Neovim (`lua/chatollama/prompts/editor.lua`)

- `:ChatOllama prompt list` — picker exibindo `id`, `title`, `category`, `mode` e tag de origem (`[builtin]`, `[user]`, `[project]`).
- `:ChatOllama prompt new [id]` — gera skeleton YAML válido em `stdpath("config")/chatollama/prompts/` e abre o buffer.
- `:ChatOllama prompt edit [id]` — se ativo for `builtin`, executa **copy-on-write** automático para `stdpath("config")/chatollama/prompts/` e abre para edição.
- `:ChatOllama prompt clone <src> <dst>` — duplica template existente com novo `id`.
- `:ChatOllama prompt reset [id]` — remove override da camada `user` (com confirmação) restaurando o `builtin`.
- `:ChatOllama prompt delete [id]` — remove template customizado do usuário.

## 4. Migração do Catálogo Inicial

Migrar todas as 15 ações de `lua/chatollama/flows/actions/actions.json` (`complete_code`, `grammar_correction`, `translate`, `keywords`, `docstring`, `add_tests`, `optimize_code`, `summarize`, `fix_bugs`, `explain_code`, `roxygen_edit`, `code_readability_analysis`, `fix_diagnostic`, `explain_diagnostic`, `fix_diagnostics`) e adicionar os novos templates (`agent_coder`, `agent_debugger`, `refactor_minimal`, `pr_reviewer`, `commit_message`, `architecture_reviewer`).

## Validação
- Executar `nvim --headless -u NONE -l tests/validate_prompts.lua` confirmando que 100% dos arquivos em `prompts/**/*.md` têm frontmatter válido, `id` único e zero URLs externas.
- Testar copy-on-write, override por camada e `reset` na suíte `mini.test`.

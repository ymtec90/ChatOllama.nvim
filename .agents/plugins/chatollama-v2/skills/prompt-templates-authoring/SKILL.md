---
name: prompt-templates-authoring
description: >-
  Runbook para implementar o sistema de templates de prompts e personas embutidos em Markdown + YAML frontmatter (4 camadas, copy-on-write, hot-reload BufWritePost) no ChatOllama.nvim v2.x.
  Use ao trabalhar nas Fases 2 ou 6 ou ao criar/editar templates em prompts/.
---

# Sistema de Templates de Prompts & Personas Embutidos (Offline)

Substitui `lua/chatollama/prompts.lua` e `actions.json` pelo formato unificado descrito na Seção 8 de `docs/PRD.md`, estendido na **v2.2.0** com a camada `extension` e os templates builtin de Personas PM / Tech Lead.

## 1. Formato Markdown + YAML Frontmatter

Cada arquivo `.md` em `prompts/<categoria>/<id>.md` segue este contrato:

- Campos suportados no frontmatter: `id` (obrigatório, único, `^[a-z0-9_]+$`), `title` (obrigatório), `category` (`coding` | `agent` | `diagnostics` | `writing` | `persona`), `mode` (`chat` | `edit` | `agent` | `inline`), `strategy` (`display` | `diff_inline` | `append` | `prepend` | `replace` | `quick_fix`), `model_role` (`chat` | `edit` | `agent`), `tools` (lista), `description`, `variables` (lista de objetos `{ name, source, default }`), `params` (`temperature`, `max_output_tokens`).
- Corpo do arquivo: prompt com placeholders `{{input}}`, `{{filetype}}`, `{{diagnostic}}`, `{{diagnostics}}`, `{{selection}}`, `{{file}}`, `{{lang}}` e **zero** URLs externas (`http://`/`https://`).

## 2. Parser & Store em 4 Camadas

1. **`lua/chatollama/prompts/frontmatter.lua`:** parser YAML minimalista em Lua puro (escalares, listas simples e mapas rasos) sem dependências LuaRocks/C, retornando `{ meta, body, errors, line_map }`.
2. **`lua/chatollama/prompts/store.lua`:** carrega e mescla por `id` na ordem crescente de precedência:
   - Camada 1 (`builtin`, somente leitura): `<plugin_root>/prompts/**/*.md`
   - Camada 2 (`extension`, somente leitura): diretórios `prompts_dir` registrados via `extensions.register()`
   - Camada 3 (`user`, editável): `vim.fn.stdpath("config") .. "/chatollama/prompts/**/*.md"`
   - Camada 4 (`project`, opt-in via `prompts.enable_project_dir = true`): `<workspace_root>/.chatollama/prompts/**/*.md`
3. **Copy-on-Write & Hot-Reload (`BufWritePost`):** editar um template `builtin` ou `extension` copia automaticamente para `user_dir`; ao salvar arquivos `user`/`project`, revalida via `vim.diagnostic` e recarrega o registro sem reiniciar o Neovim.

## 3. Fluxo CRUD no Neovim (`lua/chatollama/prompts/editor.lua`)

- `:ChatOllama prompt list` — picker exibindo `[builtin]` / `[extension]` / `[user]` / `[project]`.
- `:ChatOllama prompt new [id]` — gera skeleton YAML válido em `stdpath("config")/chatollama/prompts/` e abre o buffer.
- `:ChatOllama prompt edit [id]` — *copy-on-write* automático para `user_dir` quando `builtin` ou `extension`.
- `:ChatOllama prompt clone <src> <dst>` — duplica template existente com novo `id`.
- `:ChatOllama prompt reset [id]` — remove override da camada `user` restaurando `builtin`.
- `:ChatOllama prompt delete [id]` — remove template da camada `user` (bloqueado para `builtin`, `extension` e `project`).

## 4. Catálogo Builtin (21 Base + 6 Personas PM/Tech Lead v2.2.0)

- 21 templates originais (`agent/`, `coding/`, `diagnostics/`, `writing/`).
- 6 templates em `prompts/persona/*.md` (em inglês, instruindo o modelo a responder no idioma da entrada do usuário, editáveis via copy-on-write):
  - `pm_tech_lead` (`chat`, `[]`)
  - `pm_code_review` (`chat`, `[]`)
  - `pm_architecture` (`agent`, `[read_file, search_grep, list_files]`)
  - `pm_task_breakdown` (`chat`, `[]`)
  - `pm_tdd_planning` (`chat`, `[]`)
  - `pm_tech_debt` (`agent`, `[read_file, search_grep, list_files, diagnostics_lsp]`)

## Validação
- Executar `nvim --headless -u NONE -l tests/validate_prompts.lua` confirmando que 100% dos arquivos em `prompts/**/*.md` têm frontmatter válido, `id` único, placeholders conhecidos e zero URLs externas.
- Testar copy-on-write (inclusive da camada `extension`), override em 4 camadas e `reset` na suíte `mini.test`.

---
name: neovim-plugin-cicd
description: >-
  Runbook para implementar e validar higiene do repositório, testes headless com mini.test e workflows ci.yml e release.yml no GitHub Actions para o ChatOllama.nvim v2.x.
  Use ao executar a Fase 0 ou ao manter testes, linters e automação de release (incluindo v2.2.0).
---

# CI/CD, Higiene do Repositório & Testes Headless

Implementa a governança e automação descritas na Seção 10 de `docs/PRD.md`, mantidas e expandidas para a **v2.2.0**.

## 1. Gate Completo de Higiene, Lint & Testes (Todos devem sair com código `0`)

```bash
bash tests/check_hygiene.sh
stylua --check lua tests plugin
selene lua tests plugin
lua-language-server --check=lua --checklevel=Warning --configpath="$PWD/.luarc.json"
nvim --headless -u NONE -l tests/validate_prompts.lua
nvim --headless --noplugin -u tests/minimal_init.lua -c "lua MiniTest.run()" -c "qa!"
nvim --headless -u NONE -c "helptags doc" -c "qa!" && rm -f doc/tags
```

## 2. Invariantes Verificadas Automaticamente

- `tests/check_hygiene.sh`: bloqueia `Icon\r`, `.DS_Store`, BOM UTF-8, URLs HTTP/HTTPS externas em `lua/`, `require("nui.*")`, `require("plenary.*")`, `require("telescope.*")` e APIs depreciadas (`vim.loop`, `nvim_buf_set_option`, `nvim_win_set_option`).
- `tests/validate_prompts.lua`: valida todos os templates em `prompts/**/*.md` (21 base + 6 `prompts/persona/*.md`), checando frontmatter, `id` único, placeholders conhecidos e ausência de URLs externas.
- `tests/minimal_init.lua`: isola `XDG_DATA_HOME` / dados de sessão para não tocar `$HOME/.local/share/nvim` real do usuário durante testes.

## 3. Cobertura Obrigatória (`tests/`)

- **Núcleo v2.0–v2.1.0:** `test_presets`, `test_config`, `test_provider_ollama`, `test_provider_decision`, `test_providers_orchestrator`, `test_prompts_frontmatter`, `test_prompts_store`, `test_prompts_editor`, `test_context_budget`, `test_context_project`, `test_context_rag`, `test_agent_policy`, `test_agent_tools`, `test_agent_loop`, `test_ui_sidebar`, `test_ui_diff`, `test_ui_winbar_picker`, `test_commands_and_init`, `test_health`.
- **Expansão v2.2.0:**
  - `tests/test_context_basket.lua`
  - `tests/test_memory_session.lua`
  - `tests/test_pm_and_personas.lua`
  - `tests/test_rag_project.lua`
  - `tests/test_extensions_and_pm_bridge.lua`
- Usar sempre mocks determinísticos de `vim.system()` (nunca depender de rede externa ou daemon Ollama real no CI).

## 4. Workflows de CI/CD

- `.github/workflows/ci.yml`: jobs `lint-and-format` (`StyLua`, `Selene`, `LuaLS`), `repo-hygiene` (`check_hygiene.sh` + `validate_prompts.lua`) e `test` (matriz Linux + macOS).
- `.github/workflows/release.yml`: `release-please-action@v4` guiado por Conventional Commits + validação `:helptags doc` em `doc/chatollama.txt`.
- `.github/dependabot.yml`: atualizações semanais de `github-actions`.

---
name: neovim-plugin-cicd
description: >-
  Runbook para implementar e validar higiene do repositório, testes headless com mini.test e workflows ci.yml e release.yml no GitHub Actions para o ChatOllama.nvim v2.0.
  Use ao executar a Fase 0 ou ao manter testes, linters e automação de release.
---

# CI/CD, Higiene do Repositório & Testes Headless

Implementa a governança e automação descritas na Seção 10 de `docs/PRD.md`.

## 1. Higiene do Repositório (Pré-requisito)

1. Localizar e remover arquivos residuais de Finder/macOS (`Icon\r`, `.DS_Store`) com `git rm` / `rm` e adicioná-los ao `.gitignore`.
2. Remover `.github/workflows/default.yml` legado após ativar `.github/workflows/ci.yml`.
3. Garantir ausência de URLs externas hardcoded para prompts/recursos em `lua/`.

## 2. Workflow de CI (`.github/workflows/ci.yml`)

Configurar triggers `push` (`main`) e `pull_request` com 3 jobs:

1. **`lint-and-format` (`ubuntu-latest`):**
   - `actions/checkout@v4`
   - `JohnnyMorganz/stylua-action@v4` com `--check lua tests plugin` (respeitando `.stylua.toml`)
   - `Kampfkarren/selene-action@v1` (com `selene.toml` configurado para Neovim)
   - Checagem LuaCATS (`lua-language-server --check`) quando aplicável
2. **`repo-hygiene` (`ubuntu-latest`):**
   - Falhar se detectar `Icon\r` ou `.DS_Store`.
   - Falhar se detectar chamadas HTTP externas hardcoded em `lua/`.
   - Rodar `nvim --headless -u NONE -l tests/validate_prompts.lua` para validar todos os frontmatters YAML em `prompts/**/*.md`.
3. **`test` (Matriz `os: [ubuntu-latest, macos-latest]` × `neovim: [stable, nightly]`):**
   - Setup do Neovim (`rhysd/action-setup-vim@v1` ou `neovim/setup-neovim`) + `mini.test` em `tests/minimal_init.lua`.
   - Executar `nvim --headless -u tests/minimal_init.lua -c "lua MiniTest.run()" -c "qa!"`.

## 3. Workflow de CD & Governança (`.github/workflows/release.yml`, `dependabot.yml`)

- **`googleapis/release-please-action@v4`** em `push` para `main`: gera PR de release via Conventional Commits, atualiza `CHANGELOG.md`, cria tag SemVer e GitHub Release.
- **`kdheepak/panvimdoc`**: gera/atualiza `doc/chatollama.txt` automaticamente na publicação da release.
- **`.github/dependabot.yml`**: atualizações semanais de `github-actions`.

## 4. Padrão de Testes Headless (`tests/`)

- Migrar `lua/tests/chatollama/utils_spec.lua` e `lua/tests/chatollama/context/project_spec.lua` para `mini.test`.
- Mockar `vim.system()` de forma determinística (nunca depender de rede ou Ollama real no CI).
- Cobrir obrigatoriamente: presets (`edge_8gb` / `hackintosh_i5_7300u_8gb`), streaming NDJSON, unload `keep_alive = 0`, parser YAML frontmatter, store 3 camadas + copy-on-write, `Context Budget` e política de segurança de tools (3 níveis + `denylist` + undo).

## Validação
- Rodar `stylua --check`, `selene` (se instalado) e `nvim --headless -u tests/minimal_init.lua -c "lua MiniTest.run()" -c "qa!"` localmente antes de concluir.
- Conferir sintaxe YAML de `.github/workflows/ci.yml` e `.github/workflows/release.yml`.

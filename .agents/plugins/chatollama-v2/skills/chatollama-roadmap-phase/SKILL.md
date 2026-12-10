---
name: chatollama-roadmap-phase
description: >-
  Runbook mestre para planejar, delegar e validar a execução de cada fase (Fases 0 a 6) do ChatOllama.nvim conforme docs/PRD.md e escopo v2.2.0.
  Use sempre que o usuário pedir para iniciar, continuar ou auditar uma fase do roadmap do plugin.
---

# Execução de Fase do Roadmap `ChatOllama.nvim` v2.x

Orquestra a entrega incremental das Fases 0 a 5 (`docs/PRD.md`) e da **Fase 6 (`v2.2.0` — integração híbrida `pm-agent.nvim`)**, garantindo ordem de dependências, delegação ao subagente especialista correto e validação objetiva antes de avançar.

## Mapa de Fases, Donos e Skills

| Fase | Escopo | Agente Executor | Skills Complementares |
| :--- | :--- | :--- | :--- |
| **Fase 0** | Limpeza (`Icon\r`), remoção de `default.yml`, criação de `ci.yml`, `release.yml` e base `mini.test` | `chatollama-qa-ci` | `neovim-plugin-cicd` |
| **Fase 1** | `config.lua` v2, `presets/edge_8gb.lua` (`hackintosh_i5_7300u_8gb`), `health.lua`, `providers/ollama.lua` (`vim.system()`) | `chatollama-core-dev` | `ollama-liquid-edge` |
| **Fase 2** | Parser frontmatter YAML, store, migração de `actions.json` → `prompts/**/*.md`, CRUD e hot-reload | `chatollama-ui-prompts-dev` | `prompt-templates-authoring` |
| **Fase 3** | `ui/sidebar.lua`, `ui/diff.lua`, `ui/winbar.lua`, `ui/picker.lua`, remoção de `nui`/`plenary`/`telescope` | `chatollama-ui-prompts-dev` | `neovim-native-ui` |
| **Fase 4** | `agent/loop.lua`, `agent/policy.lua`, 6 tools MVP, `context/budget.lua` e `@refs` | `chatollama-core-dev` | `code-agent-harness` |
| **Fase 5** | `context/rag.lua` (`LFM2.5-embedding`), `providers/decision.lua` (`d1`/`LFM2.5-encoder`), release `v2.0.0` (`v2.1.0` removeu shims v1) | `chatollama-core-dev` + `chatollama-qa-ci` | `ollama-liquid-edge`, `neovim-plugin-cicd` |
| **Fase 6 (`v2.2.0`)** | Integração híbrida `pm-agent.nvim`: Context Basket (`@basket` + `ui/basket.lua`), Memória Persistente (`memory/init.lua`), 6 Personas PM/Tech Lead, Project RAG, `extensions.lua` & bridge `integrations/pm_agent.lua` | `chatollama-core-dev` + `chatollama-ui-prompts-dev` + `chatollama-qa-ci` | `pm-integration-extensions`, `code-agent-harness`, `neovim-native-ui` |

## Passos de Execução

1. **Carregar contexto da fase:**
   - Leia `docs/PRD.md` (e, na Fase 6, a skill `pm-integration-extensions/SKILL.md`).
   - Verifique via `git status` e leitura dos módulos atuais se os critérios de aceite da fase anterior já estão atendidos.
2. **Ativar skill e agente da fase:**
   - Leia as skills complementares listadas na tabela acima.
   - Delegue a implementação ao agente executor correspondente (ou execute diretamente seguindo as invariantes de `AGENTS.md`).
3. **Executar verificações da fase (Definition of Done):**
   - Higiene: `bash tests/check_hygiene.sh`.
   - Formatação: `stylua --check lua tests plugin`.
   - Lint estático: `selene lua tests plugin` e `lua-language-server --check=lua --checklevel=Warning --configpath="$PWD/.luarc.json"`.
   - Prompts: `nvim --headless -u NONE -l tests/validate_prompts.lua`.
   - Testes headless: `nvim --headless --noplugin -u tests/minimal_init.lua -c "lua MiniTest.run()" -c "qa!"`.
   - Vimdoc: `nvim --headless -u NONE -c "helptags doc" -c "qa!" && rm -f doc/tags`.
4. **Auditoria arquitetural:**
   - Acione `chatollama-architect` para revisar os diffs da fase contra os critérios de aceite de `docs/PRD.md` e `AGENTS.md`.
   - Só declare a fase concluída após resolver qualquer achado `BLOQUEANTE`.

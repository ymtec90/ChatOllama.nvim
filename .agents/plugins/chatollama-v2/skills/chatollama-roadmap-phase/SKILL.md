---
name: chatollama-roadmap-phase
description: >-
  Runbook mestre para planejar, delegar e validar a execução de cada fase (Fases 0 a 5) da refatoração v2.0 do ChatOllama.nvim conforme docs/PRD.md.
  Use sempre que o usuário pedir para iniciar, continuar ou auditar uma fase do roadmap de refatoração do plugin.
---

# Execução de Fase do Roadmap `ChatOllama.nvim` v2.0

Orquestra a entrega incremental das Fases 0 a 5 especificadas em `docs/PRD.md` (Seção 11), garantindo ordem de dependências, delegação ao subagente especialista correto e validação objetiva antes de avançar.

## Mapa de Fases, Donos e Skills

| Fase | Escopo | Agente Executor | Skills Complementares |
| :--- | :--- | :--- | :--- |
| **Fase 0** | Limpeza (`Icon\r`), remoção de `default.yml`, criação de `ci.yml`, `release.yml` e base `mini.test` | `chatollama-qa-ci` | `neovim-plugin-cicd` |
| **Fase 1** | `config.lua` v2, `presets/edge_8gb.lua` (`hackintosh_i5_7300u_8gb`), `health.lua`, `providers/ollama.lua` (`vim.system()`) | `chatollama-core-dev` | `ollama-liquid-edge` |
| **Fase 2** | Parser frontmatter YAML, store 3 camadas, migração de `actions.json` → `prompts/**/*.md`, CRUD e hot-reload | `chatollama-ui-prompts-dev` | `prompt-templates-authoring` |
| **Fase 3** | `ui/sidebar.lua`, `ui/diff.lua`, `ui/winbar.lua`, `ui/picker.lua`, remoção de `nui`/`plenary`/`telescope` | `chatollama-ui-prompts-dev` | `neovim-native-ui` |
| **Fase 4** | `agent/loop.lua`, `agent/policy.lua`, 6 tools MVP, `context/budget.lua` e `@refs` | `chatollama-core-dev` | `code-agent-harness` |
| **Fase 5** | `context/rag.lua` (`LFM2.5-embedding`), `providers/decision.lua` (`d1`/`LFM2.5-encoder`), shims `vim.deprecate()`, release `v2.0.0` | `chatollama-core-dev` + `chatollama-qa-ci` | `ollama-liquid-edge`, `neovim-plugin-cicd` |

## Passos de Execução

1. **Carregar contexto da fase:**
   - Leia a Seção 11 e a seção técnica correspondente em `docs/PRD.md`.
   - Verifique via `git status` e leitura dos módulos atuais se os critérios de aceite da fase anterior já estão atendidos.
2. **Ativar skill e agente da fase:**
   - Leia a skill complementar listada na tabela acima.
   - Delegue a implementação ao agente executor correspondente (ou execute diretamente seguindo as invariantes de `AGENTS.md`).
3. **Executar verificações da fase (Definition of Done):**
   - Formatação: `stylua --check lua tests plugin` (ou nos arquivos criados).
   - Lint estático: `selene lua tests plugin` (quando configurado).
   - Testes headless: `nvim --headless -u tests/minimal_init.lua -c "lua MiniTest.run()" -c "qa!"`.
   - Higiene: confirmar ausência de `Icon\r`, `.DS_Store`, APIs depreciadas (`nvim_buf_set_option`, `vim.loop`) e `curl` externo.
4. **Auditoria arquitetural:**
   - Acione `chatollama-architect` para revisar os diffs da fase contra os critérios de aceite de `docs/PRD.md`.
   - Só declare a fase concluída após resolver qualquer achado `BLOQUEANTE`.

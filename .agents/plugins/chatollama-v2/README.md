# ChatOllama.nvim v2.x Dev Kit

Plugin de workspace do Antigravity derivado de [docs/PRD.md](../../../docs/PRD.md) e estendido para a **v2.2.0** do `ChatOllama.nvim`, com foco em baixo footprint, execução 100% offline, modelos edge da Liquid AI (`LFM3`, `d1`, `LFM2.5-encoder`, `LFM2.5-embedding`), UI nativa em Neovim `>= 0.10`, integração híbrida com `pm-agent.nvim` e esteira de CI/CD.

## Estrutura do Plugin

```text
.agents/plugins/chatollama-v2/
├── plugin.json
├── README.md
├── rules/
│   └── AGENTS.md                             # Invariantes arquiteturais always-on (v2.0–v2.2.0)
├── agents/
│   ├── chatollama-architect.md               # Revisor/Arquiteto v2.x (read-only)
│   ├── chatollama-core-dev.md                # Core, Presets Edge, Provedores, Basket, Memory & RAG
│   ├── chatollama-ui-prompts-dev.md          # UI Nativa Neovim 0.10+, Personas & Prompts
│   └── chatollama-qa-ci.md                   # QA Headless (mini.test) & CI/CD GitHub Actions
└── skills/
    ├── chatollama-roadmap-phase/SKILL.md     # Orquestração por fase (Fases 0–6)
    ├── ollama-liquid-edge/SKILL.md           # Provedores, Presets & Liquid AI Edge
    ├── code-agent-harness/SKILL.md           # Loop agêntico, 6 tools MVP, Basket, Segurança & Budget
    ├── neovim-native-ui/SKILL.md             # Sidebar, Basket UI, Diff Inline, Winbar, Pickers & CLI
    ├── prompt-templates-authoring/SKILL.md   # Parser YAML, Store 4 camadas, Personas & CRUD
    ├── pm-integration-extensions/SKILL.md    # Runbook v2.2.0: PM/Tech Lead, Memory, Extension API & Bridge
    └── neovim-plugin-cicd/SKILL.md           # ci.yml, release.yml, hygiene & testes headless
```

## Mapeamento Fases do PRD → Agente & Skills

| Fase | Escopo | Agente Responsável | Skills Principais | Revisor |
| :--- | :--- | :--- | :--- | :--- |
| **Fase 0** | Higiene do repo (`Icon\r`), `ci.yml`, `release.yml`, `mini.test` | `chatollama-qa-ci` | `chatollama-roadmap-phase`, `neovim-plugin-cicd` | `chatollama-architect` |
| **Fase 1** | `config.lua` v2, `presets/edge_8gb.lua`, `health.lua`, `providers/ollama.lua` | `chatollama-core-dev` | `chatollama-roadmap-phase`, `ollama-liquid-edge` | `chatollama-architect` |
| **Fase 2** | Parser YAML frontmatter, store, migração de `actions.json`, CRUD | `chatollama-ui-prompts-dev` | `chatollama-roadmap-phase`, `prompt-templates-authoring` | `chatollama-architect` |
| **Fase 3** | UI nativa (`sidebar`, `diff`, `winbar`, `picker`), zero dependências | `chatollama-ui-prompts-dev` | `chatollama-roadmap-phase`, `neovim-native-ui` | `chatollama-architect` |
| **Fase 4** | Harness Code Agent, 6 tools MVP, política 3 níveis, `Context Budget` | `chatollama-core-dev` | `chatollama-roadmap-phase`, `code-agent-harness` | `chatollama-architect` |
| **Fase 5** | `LFM2.5-embedding` sob demanda, `d1`/`LFM2.5-encoder`, release `v2.0.0` | `chatollama-core-dev` + `chatollama-qa-ci` | `ollama-liquid-edge`, `neovim-plugin-cicd` | `chatollama-architect` |
| **Fase 6 (v2.2.0)** | Integração híbrida `pm-agent.nvim`: Context Basket (`@basket`), Memória Persistente, Personas PM/Tech Lead, Project RAG, Extension API & Bridge opcional | `chatollama-core-dev` + `chatollama-ui-prompts-dev` + `chatollama-qa-ci` | `pm-integration-extensions`, `code-agent-harness`, `neovim-native-ui` | `chatollama-architect` |

---
name: pm-integration-extensions
description: >-
  Runbook da v2.2.0 para a integração híbrida com pm-agent.nvim: Context Basket nativo (@basket + ui/basket.lua), Memória Persistente de Projeto (stdpath data + importação .pm-agent-history.json + /compact), Personas PM/Tech Lead, Project RAG, Extension API pública e bridge opcional.
  Use ao implementar, estender ou auditar recursos da Fase 6 / v2.2.0.
---

# Integração Híbrida `pm-agent.nvim` & Extension API (`v2.2.0`)

Define os contratos normativos dos recursos introduzidos na **v2.2.0** do `ChatOllama.nvim`, garantindo zero dependências obrigatórias (`nui.nvim`/`plenary.nvim` proibidos) e conformidade integral com o preset `edge_8gb` (`i5-7300U` · 8 GB RAM).

## 1. Context Basket Nativo (`context/basket.lua`, `ui/basket.lua`)

- Estado isolado por `workspace_root`; todo caminho passa por `policy.resolve_safe_path()` e validação `vim.uv.fs_stat`.
- `get_file_stats(filepath)` detecta binários (null byte em 1 KB), conta linhas, formata tamanho e estima tokens via `context/budget.lua`.
- `budget_summary()` compara o total de tokens da cesta contra `budget.allocate(num_ctx, max_output_tokens).context` (40% de `num_ctx`).
- `ui/basket.lua` renderiza float nativo `65% × 45%` (`nvim_open_win`), título com tokens/orçamento (`[OVER BUDGET]` se excedido) e keymaps `dd`, `a`, `c`, `<CR>`, `q`/`<Esc>`.
- `context/init.lua` resolve `@basket` (ou anexa automaticamente se `basket.auto_attach == true`).

## 2. Memória Persistente de Projeto (`memory/init.lua`)

- Armazenamento padrão em `stdpath("data")/chatollama/sessions/<slug>_<sha256_16>.json` (ou `.chatollama/history.json` quando `memory.storage == "workspace"`).
- **Importação de `.pm-agent-history.json`:** não destrutiva; ocorre automaticamente na primeira abertura se não existir sessão prévia e `memory.import_pm_agent_history == true`, ou manualmente via `:ChatOllama session import`.
- **Sliding Window & `/compact`:** `trim()` aplica `max_messages` + `compress_chars`; `compact()` condensa turnos antigos em `session.summary` mantendo os últimos 2 turnos intactos (com fallback `compact_offline()`).
- Carregamento estritamente lazy em `sidebar.open()` (nunca durante `setup()`).

## 3. Personas Ativas & Fluxos `:ChatOllama pm`

- 6 templates em `prompts/persona/*.md` (`pm_tech_lead`, `pm_code_review`, `pm_architecture`, `pm_task_breakdown`, `pm_tdd_planning`, `pm_tech_debt`), escritos em inglês com instrução explícita para responder no idioma do usuário.
- `sidebar.set_persona(id)` injeta o prompt da persona (combinado com `session_summary`) e atualiza o badge `@<id>` no `winbar.lua`.
- Subcomandos: `:ChatOllama pm [chat|review|basket|action|project]` e `:ChatOllama persona [id|list|clear]`.

## 4. Extension API Pública (`extensions.lua`, `init.lua`)

```lua
require("chatollama").register_extension({
  name = "pm_agent",
  prompts_dir = "/path/to/prompts", -- camada "extension" (builtin < extension < user < project)
  personas = { ... },
  context_sources = { ["@ref"] = function(arg, ctx) return { { label = ..., content = ... } } end },
  subcommands = { mycmd = { run = function(args, opts) end, complete = function(lead, parts) end } },
  on_health = function() end,
})
```

- Subcomandos core (`chat`, `agent`, `edit`, `run`, `prompt`, `preset`, `models`, `status`, `stop`, `basket`, `pm`, `persona`, `session`, `rag`) não podem ser sobrescritos por extensões.

## 5. Bridge Opcional `pm-agent.nvim` (`integrations/pm_agent.lua`)

- Detecção exclusivamente via `pcall(require, "pm_agent.basket")`.
- Aliases `:PM*` (`:PMAgent`, `:PMReview`, `:PMAdd`, `:PMBasket`, `:PMProject`, `:PMAction`) só são registrados quando `integrations.pm_agent.legacy_commands == true`, usando closures lazy para `:ChatOllama`.
- `:ChatOllama basket import` importa caminhos de `pm_agent.basket.get_all()` validando cada um via `policy.resolve_safe_path()`.

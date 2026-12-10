---
name: ollama-liquid-edge
description: >-
  Guia de implementação dos provedores de inferência (API nativa Ollama via vim.system, openai_compat, decision adapter), presets de hardware (edge_8gb / balanced_16gb), orquestração Liquid AI (LFM3, d1, LFM2.5), Project RAG edge-safe e :checkhealth chatollama.
  Use ao trabalhar nas Fases 1, 5 ou 6 ou ao ajustar parâmetros de modelo, RAM, CPU, Basket e RAG.
---

# Provedores, Presets Edge, Project RAG & Orquestração Liquid AI

Implementa a camada de inferência local e gestão estrita de memória/CPU descrita nas Seções 3, 4 e 5 de `docs/PRD.md`, incluindo os limites calibrados da **v2.2.0** para Basket, Memória e Project RAG.

## 1. Presets `edge_8gb` (`hackintosh_i5_7300u_8gb`) vs. `balanced_16gb`

Calibrado para **Hackintosh macOS Sequoia · Intel Core `i5-7300U` (2C/4T, Kaby Lake-U, 15W TDP, CPU-only AVX2) · 8 GB RAM**:

- **Inferência `edge_8gb`:** `num_thread = 2` (estritamente igual aos 2 núcleos físicos), `num_batch = 64`, `num_ctx = 4096` (`2048` em `low_power`), `max_output_tokens = 768`, `memory_policy = "single_active"` (`keep_alive = 0` + `/api/ps`), `ram_budget_mb = 2200`, `keep_alive = "45s"`, `agent.max_steps = 5`.
- **Caps v2.2.0 `edge_8gb`:** `basket = { max_files = 8, max_lines_per_file = 150 }`, `memory = { max_messages = 10, compress_chars = 12000 }`, `agent.rag = { auto_index = false, project_max_files = 25, project_max_chunks = 80, batch_size = 20 }`.
- **Caps `balanced_16gb`:** `memory_policy = "coexist_embed"`, `num_ctx = 8192`, `num_batch = 256`, `keep_alive = "5m"`, `ram_budget_mb = 8192`, `agent.max_steps = 10`, `basket = { max_files = 16, max_lines_per_file = 300 }`, `memory = { max_messages = 20, compress_chars = 24000 }`, `agent.rag = { auto_index = false, project_max_files = 60, project_max_chunks = 200, batch_size = 25 }`.

## 2. Contrato de Provedores & API Nativa Ollama

1. Contrato comum em `lua/chatollama/providers/init.lua`: `chat_stream`, `embed`, `decide`, `list_models`, `unload`, `health`.
2. `lua/chatollama/providers/ollama.lua` usando **apenas `vim.system()`**: `/api/chat` (NDJSON + tool calling), `/api/embed`, `/api/tags`, `/api/ps`, `/api/show`, unload (`keep_alive = 0`) e cancelamento limpo (`proc:kill("sigterm")`).
3. `openai_compat.lua` (`/v1/*`) e `decision.lua` (`d1` / `LFM2.5-encoder`, opt-in).

## 3. Project-Scope RAG Edge-Safe & Fallback Gracioso (`context/rag.lua`)

- **Nível A:** `LFM3` + `LFM2.5-embedding` + `d1`/`LFM2.5-encoder`.
- **Nível B:** `LFM3` + `LFM2.5-embedding` (lotes assíncronos `batch_size = 20` via `rag.index_project()`, `vim.uv.fs_scandir` ignorando `.git`/`node_modules`/`__pycache__`/`.venv`/`build`/`dist`/`target`, cache por `mtime`, unload explícito sob `single_active`).
- **Nível C (`edge_8gb` padrão):** apenas `LFM3`; `rag.index_project()` retorna imediatamente `{ ok = false, fallback = true, level = "C" }` sem bloquear e `@search:` / `:ChatOllama pm project` degradam para `rg`/`grep` + LSP.

## 4. Healthcheck (`lua/chatollama/health.lua`)

`M.check()` (`ChatOllama.nvim (v2.2)`):
- Valida Neovim `>= 0.10.0`, `curl`, `rg`/`git`, hardware físico/lógico, RAM/swap, `/api/tags`, `/api/ps`, env vars edge e nível Liquid AI.
- Seção v2.2.0 **`Project Memory, Basket & Extensions`**: reporta configuração de `memory`, caminho da sessão ativa, detecção de `.pm-agent-history.json`, presença de `pm-agent.nvim` + status de `legacy_commands`, extensões registradas e executa `extensions.run_health()`.

## Validação
- Executar testes unitários em `tests/` mockando `vim.system()` para verificar streaming NDJSON fragmentado, unload `keep_alive = 0` em `single_active`, resolução de presets `edge_8gb` vs `balanced_16gb`, `rag.index_project()` em lotes + cancelamento e fallback dos Níveis A/B/C.

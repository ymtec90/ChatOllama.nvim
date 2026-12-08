---
name: ollama-liquid-edge
description: >-
  Guia de implementação dos provedores de inferência (API nativa Ollama via vim.system, openai_compat, decision adapter), presets de hardware (edge_8gb / hackintosh_i5_7300u_8gb), orquestração Liquid AI (LFM3, d1, LFM2.5-encoder, LFM2.5-embedding) e :checkhealth chatollama.
  Use ao trabalhar nas Fases 1 ou 5 ou ao ajustar parâmetros de modelo, RAM e CPU.
---

# Provedores, Presets Edge & Orquestração Liquid AI

Implementa a camada de inferência local e gestão estrita de memória/CPU descrita nas Seções 3, 4 e 5 de `docs/PRD.md`.

## 1. Preset Alvo `edge_8gb` (Alias: `hackintosh_i5_7300u_8gb`)

Calibrado para **Hackintosh macOS Sequoia · Intel Core `i5-7300U` (2 núcleos físicos / 4 threads HT, Kaby Lake-U, 15W TDP, CPU-only AVX2) · 8 GB RAM**:

- `num_thread = 2` (estritamente os 2 núcleos físicos; nunca 3 ou 4 para evitar contenção AVX2/L3 e *thermal throttling* em 15W).
- `num_batch = 64`
- `num_ctx = 4096` (modo `low_power` opcional: `2048`)
- `max_output_tokens = 768`
- `memory_policy = "single_active"` (no máximo 1 modelo residente; descarregar anterior com `keep_alive = 0` e confirmar via `GET /api/ps` antes de carregar outro)
- `ram_budget_mb = 2200` (teto preventivo antes de acionar swap no macOS)
- `keep_alive = "45s"`
- `agent.max_steps = 5`
- `agent.rag.auto_index = false`

Manter também `balanced_16gb` (`memory_policy = "coexist_embed"`, `num_ctx = 8192`, `num_batch = 256`, `keep_alive = "5m"`, `ram_budget_mb = 8192`) e `custom`.

## 2. Contrato de Provedores & API Nativa Ollama

1. Criar contrato comum em `lua/chatollama/providers/init.lua`: `chat_stream`, `embed`, `decide`, `list_models`, `unload`, `health`.
2. Implementar `lua/chatollama/providers/ollama.lua` usando **apenas `vim.system()`**:
   - `POST /api/chat`: streaming NDJSON linha a linha (buffer parcial entre chunks), suporte a `tools`, `keep_alive` e `options` (`num_thread`, `num_batch`, `num_ctx`, `temperature`, `top_p`). Extrair telemetria (`eval_count`, `eval_duration`, `prompt_eval_count`, `prompt_eval_duration`).
   - `POST /api/embed`, `GET /api/tags`, `GET /api/ps`, `POST /api/show`.
   - `unload(model)`: enviar `POST /api/chat` com `keep_alive = 0` e `messages = {}`.
   - Cancelamento limpo via `proc:kill("sigterm")` ao acionar `:ChatOllama stop` ou `<C-c>`.
3. Implementar `lua/chatollama/providers/openai_compat.lua` para fallback em `llama-server` / `/v1/*`.
4. Implementar `lua/chatollama/providers/decision.lua` para `d1` / `LFM2.5-encoder` (endpoint local configurável; desabilitado por padrão).

## 3. Orquestração Multi-Papel & Fallback Gracioso

- **Nível A:** `LFM3` (`chat`/`agent`/`edit`) + `LFM2.5-embedding` (`embed`) + `d1`/`LFM2.5-encoder` (`router`).
- **Nível B:** `LFM3` + `LFM2.5-embedding` (roteamento determinístico em Lua).
- **Nível C:** apenas `LFM3` (fallback de busca via `rg`/LSP/buffer; zero troca de modelos).

## 4. Healthcheck (`lua/chatollama/health.lua`)

Implementar `M.check()` para `:checkhealth chatollama`:
- Validar Neovim `>= 0.10.0` e `rg`/`git` opcionais.
- Ler núcleos físicos vs. lógicos (`sysctl hw.physicalcpu hw.logicalcpu` no macOS; `/proc/cpuinfo` no Linux) e RAM livre/swap (`vm_stat`/`sysctl hw.memsize` ou `/proc/meminfo`).
- Consultar Ollama `/api/tags` e `/api/ps`.
- Verificar variáveis recomendadas (`OLLAMA_KV_CACHE_TYPE=q8_0`, `OLLAMA_FLASH_ATTENTION=1`, `OLLAMA_MAX_LOADED_MODELS=1`, `OLLAMA_NUM_PARALLEL=1`) e alertar se o modelo ativo exceder `ram_budget_mb`.

## Validação
- Executar testes unitários em `tests/` mockando `vim.system()` para verificar streaming NDJSON fragmentado, unload `keep_alive = 0` em `single_active`, resolução do alias `hackintosh_i5_7300u_8gb` e fallback dos Níveis A/B/C.

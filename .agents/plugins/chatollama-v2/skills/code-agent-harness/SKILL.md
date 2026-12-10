---
name: code-agent-harness
description: >-
  Runbook para construir o harness do Code Agent de baixo footprint (loop agêntico, política de segurança em 3 níveis, 6 tools MVP, Context Basket, Memória de Sessão e Context Budget) do ChatOllama.nvim v2.x.
  Use ao implementar ou modificar lua/chatollama/agent/, lua/chatollama/context/ e lua/chatollama/memory/.
---

# Harness do Code Agent, Context Basket, Memória & Context Budget

Implementa o loop agêntico enxuto, ferramentas seguras e gestão de contexto descritos na Seção 6 de `docs/PRD.md`, estendidos na **v2.2.0** com `@basket`, fontes de extensão e memória persistente.

## 1. Conjunto Fechado de 6 Tools MVP (`lua/chatollama/agent/tools/`)

Este conjunto é **fechado na v2.x** (não adicionar novas tools na v2.2.0). Cada tool deve validar parâmetros, respeitar limites estritos no preset `edge_8gb` e retornar erros estruturados sem quebrar o loop:

1. **`read_file` (Nível 1):** parâmetros `path`, `start_line`, `end_line`. Bloqueia *path traversal* fora do `workspace_root`; teto de **150 linhas** ou **6 KB** por chamada, informando offsets restantes quando truncado.
2. **`search_grep` (Nível 1):** parâmetros `pattern`, `glob`, `path`. Executa `rg --vimgrep` (fallback `grep -rn`) via `vim.system()` respeitando `.gitignore`; teto de **30 ocorrências**.
3. **`list_files` (Nível 1):** parâmetros `path`, `depth`. Ignora `.git`, `node_modules`, `.DS_Store`; `depth <= 3`, teto de **80 entradas**.
4. **`diagnostics_lsp` (Nível 1):** parâmetros `path`, `severity`. Lê `vim.diagnostic.get()` diretamente do Neovim (zero processo externo); teto de **25 diagnósticos**.
5. **`edit_buffer_diff` (Nível 2 — Preview + Aprovação):** parâmetros `path`, `hunks` (search/replace exato com contexto). Nunca grava diretamente: aciona `ui/diff.lua` para aprovação por hunk ou arquivo e aplica via `nvim_buf_set_lines` preservando o undo nativo (`u`).
6. **`run_shell` (Nível 3 — Confirmação Explícita):** parâmetros `command`, `cwd`. Executa via `vim.system()` com `timeout_ms = 15000`; trunca `stdout`/`stderr` a **4 KB** preservando cabeça e cauda.

## 2. Context Basket & Fontes de Extensão (`lua/chatollama/context/`)

- **`context/basket.lua` (`@basket`):**
  - Mantém arquivos por `workspace_root`; **toda** adição (`add`, `set_files`, importação de `pm_agent.basket`) passa obrigatoriamente por `policy.resolve_safe_path()` + checagem de arquivo regular via `vim.uv.fs_stat`.
  - Limites padrão no `edge_8gb`: `max_files = 8`, `max_lines_per_file = 150`; no `balanced_16gb`: `max_files = 16`, `max_lines_per_file = 300`.
  - `get_file_stats()` detecta bytes nulos (binários) nos primeiros 1 KB e calcula tokens estimados via `budget.estimate_tokens()`.
  - `budget_summary()` compara soma de tokens com `budget.allocate(num_ctx, max_output_tokens).context` (40% de `num_ctx`).
- **`context/init.lua`:**
  - Expande `@basket` (e anexa automaticamente se `basket.auto_attach == true`) + resolve `@<ext_source>` via `extensions.resolve_context_token()` dentro dos blocos do `Context Budget`.

## 3. Memória Persistente & Context Budget (`lua/chatollama/memory/`, `context/budget.lua`)

- **`memory/init.lua`:** persiste sessões em `stdpath("data")/chatollama/sessions/<slug>_<sha256_16>.json` por padrão (`storage = "data"`), com janela deslizante (`max_messages`), teto em caracteres (`compress_chars`), `compact()` / `compact_offline()` (preservando os 2 turnos mais recentes e gerando `session.summary`) e importação não destrutiva de `.pm-agent-history.json`.
- **`budget.pack()`:**
  - ~20% system prompt (incluindo persona ativa + `session_summary`) + schema compacto das tools
  - ~40% `@refs` (`@file`, `@buffer`, `@selection`, `@lsp`, `@diagnostics`, `@project`, `@search`, `@basket`, `@ext`) + saídas de tools
  - ~20% histórico recente (*sliding window*)
  - ~20% reserva de geração (`max_output_tokens = 768` no `edge_8gb`)

## Validação
- Testar em `tests/` com mocks de `vim.system()`: bloqueio de *path traversal* (`../`) e symlinks no `basket` e nas tools, truncamento de saída > 6 KB / 150 linhas, `denylist` no `run_shell`, `max_steps`, undo (`u`) após `edit_buffer_diff` e compactação/persistência de sessão isolada em diretório temporário.

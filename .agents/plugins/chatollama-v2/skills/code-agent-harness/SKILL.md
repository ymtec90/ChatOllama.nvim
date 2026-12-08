---
name: code-agent-harness
description: >-
  Runbook para construir o harness do Code Agent de baixo footprint (loop agêntico, política de segurança em 3 níveis, 6 tools MVP e Context Budget) do ChatOllama.nvim v2.0.
  Use ao implementar ou modificar lua/chatollama/agent/ e lua/chatollama/context/.
---

# Harness do Code Agent & Context Budget

Implementa o loop agêntico enxuto, ferramentas seguras e gestão de contexto descritos na Seção 6 de `docs/PRD.md`.

## 1. Conjunto Fechado de 6 Tools MVP (`lua/chatollama/agent/tools/`)

Cada tool deve validar parâmetros, respeitar limites estritos no preset `edge_8gb` e retornar erros estruturados sem quebrar o loop:

1. **`read_file` (Nível 1):** parâmetros `path`, `start_line`, `end_line`. Bloqueia *path traversal* fora do `workspace_root`; teto de **150 linhas** ou **6 KB** por chamada, informando offsets restantes quando truncado.
2. **`search_grep` (Nível 1):** parâmetros `pattern`, `glob`, `path`. Executa `rg --vimgrep` (fallback `grep -rn`) via `vim.system()` respeitando `.gitignore`; teto de **30 ocorrências**.
3. **`list_files` (Nível 1):** parâmetros `path`, `depth`. Ignora `.git`, `node_modules`, `.DS_Store`; `depth <= 3`, teto de **80 entradas**.
4. **`diagnostics_lsp` (Nível 1):** parâmetros `path`, `severity`. Lê `vim.diagnostic.get()` diretamente do Neovim (zero processo externo); teto de **25 diagnósticos**.
5. **`edit_buffer_diff` (Nível 2 — Preview + Aprovação):** parâmetros `path`, `hunks` (search/replace exato com contexto). Nunca grava diretamente: aciona `ui/diff.lua` para aprovação por hunk ou arquivo e aplica via `nvim_buf_set_lines` preservando o undo nativo (`u`).
6. **`run_shell` (Nível 3 — Confirmação Explícita):** parâmetros `command`, `cwd`. Executa via `vim.system()` com `timeout_ms = 15000`; trunca `stdout`/`stderr` a **4 KB** preservando cabeça e cauda.

## 2. Política de Segurança em 3 Níveis (`lua/chatollama/agent/policy.lua`)

- **Nível 1 (Read-only):** automático dentro do `workspace_root`.
- **Nível 2 (Buffer write):** aprovação obrigatória via preview de diff.
- **Nível 3 (Shell):** modal de confirmação obrigatória exibindo comando exato e `cwd`.
  - Aplicar `denylist` padrão intransponível (`rm -rf`, `sudo`, `mkfs`, `dd if=`, pipes para `sh`, fork bombs).
  - Permitir `allowlist` read-only explícita configurada pelo usuário (ex.: `git status`, `git diff`).

## 3. Loop Agêntico (`lua/chatollama/agent/loop.lua`)

1. Resolver intenção/roteamento (`decision` adapter se ativo, senão heurística Lua).
2. Montar payload respeitando `Context Budget` (`lua/chatollama/context/budget.lua`):
   - ~20% system prompt + schema compacto das tools
   - ~40% `@refs` (`@file`, `@buffer`, `@selection`, `@lsp`, `@diagnostics`, `@project`, `@search`) + saídas de tools
   - ~20% histórico recente (*sliding window*)
   - ~20% reserva de geração (`max_output_tokens = 768`)
3. Garantir `memory_policy` (`single_active` descarregando modelo anterior antes de chamar `LFM3`).
4. Detectar chamadas de tool repetidas idênticas (anti-loop) e parar em `step >= max_steps` (`5` no `edge_8gb`) ou cancelamento (`<C-c>`).

## Validação
- Testar em `tests/` com mocks de `vim.system()`: bloqueio de *path traversal* (`../`), truncamento de saída > 6 KB / 150 linhas, bloqueio da `denylist` no `run_shell`, contagem de `max_steps` e undo (`u`) após aplicar `edit_buffer_diff`.

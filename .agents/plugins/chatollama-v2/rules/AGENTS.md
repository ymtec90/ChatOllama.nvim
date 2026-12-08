# Regras Arquiteturais — `ChatOllama.nvim` v2.0

A fonte de verdade normativa deste repositório é `docs/PRD.md`. Toda alteração de código, template, teste ou workflow durante a refatoração v2.0 deve obedecer integralmente às invariantes abaixo.

## 1. Runtime Neovim & Zero Dependências Obrigatórias
- **Alvo mínimo:** Neovim `>= 0.10.0`.
- **Zero dependências obrigatórias:** é proibido introduzir ou manter dependências obrigatórias de `nui.nvim`, `plenary.nvim` ou `telescope.nvim` nos novos módulos v2.0 (`snacks.picker`, `fzf-lua` e `telescope.nvim` são apenas adaptadores opcionais via `pcall(require, ...)`).
- **APIs modernas apenas:** use `vim.system()` (nunca `plenary.job` ou `vim.loop.spawn`), `vim.api.nvim_set_option_value` (nunca `nvim_buf_set_option` / `nvim_win_set_option`), `vim.ui.select` / `vim.ui.input` e `vim.api.nvim_buf_set_extmark`.
- **Startup e footprint:** manter inicialização lazy (`< 15 ms`) e pegada Lua `< 15 MB`.

## 2. Privacidade & Operação 100% Offline-First
- **Zero chamadas externas em runtime:** nunca adicionar `curl` ou requisições HTTP para GitHub, CDNs ou APIs remotas no fluxo padrão do plugin (o antigo fetch de `awesome-chatgpt-prompts` foi aposentado).
- Qualquer endpoint não-local (como API hospedada Liquid) só pode existir como adaptador explícito `opt-in`, desabilitado por padrão.

## 3. Baseline de Hardware & Presets Edge (Liquid AI)
- **Hardware de referência:** Hackintosh macOS Sequoia · Intel Core `i5-7300U` (2 núcleos físicos / 4 threads HT, Kaby Lake-U, **15W TDP**, CPU-only AVX2) · **8 GB RAM**.
- **Invariantes do preset `edge_8gb` (alias `hackintosh_i5_7300u_8gb`):**
  - `num_thread = 2` (estritamente igual aos 2 núcleos físicos para evitar contenção AVX2/L3 do Hyper-Threading e *thermal throttling* em 15W).
  - `num_batch = 64`, `num_ctx = 4096`, `max_output_tokens = 768`.
  - `memory_policy = "single_active"` com unload explícito (`keep_alive = 0`) ao trocar de modelo entre `embed`, `router` e `chat`.
  - `ram_budget_mb = 2200`, `keep_alive = "45s"`, `agent.max_steps = 5`.
- **Orquestração multi-papel Liquid AI:** suportar `LFM3` (`chat`/`agent`/`edit`), `LFM2.5-embedding` (`embed` sob demanda) e `d1` / `LFM2.5-encoder` (`router`/`decision`) com **degradação graciosa nos Níveis A, B e C** (se só `LFM3` existir, o plugin funciona integralmente com heurística Lua + `rg` + LSP).
- **API Nativa do Ollama:** priorizar `/api/chat`, `/api/embed`, `/api/tags`, `/api/ps` e `/api/show` sobre `/v1/*`.

## 4. Segurança do Code Agent & Context Budget
- **Conjunto fechado de 6 tools no MVP:** `read_file`, `search_grep`, `list_files`, `diagnostics_lsp`, `edit_buffer_diff`, `run_shell` — sempre respeitando limites rígidos de saída no `edge_8gb`.
- **Política em 3 níveis:**
  1. Leitura (`read_only`): automática, confinada ao `workspace_root` (anti *path traversal*).
  2. Mutação de código (`edit_buffer_diff`): **sempre** via preview de diff e aprovação do usuário, aplicando com `nvim_buf_set_lines` para preservar o undo nativo (`u`).
  3. Shell (`run_shell`): **sempre** exige confirmação explícita mostrando comando e `cwd`, aplicando `denylist` padrão (`rm -rf`, `sudo`, `mkfs`, `dd if=`, pipes para `sh`) e `allowlist` read-only opcional.
- **Orçamento de contexto:** respeitar alocação proporcional dentro de `num_ctx` (~20% system+tools, ~40% `@refs`+tool outputs, ~20% histórico *sliding window*, ~20% reserva de saída).

## 5. Prompts, Compatibilidade & Higiene de Código
- **Prompts embutidos:** formato Markdown + YAML frontmatter em `prompts/<categoria>/<id>.md`, resolução em 3 camadas (`builtin` → `user` em `stdpath("config")/chatollama/prompts/` → `project` opt-in), copy-on-write ao editar builtins e hot-reload em `BufWritePost`.
- **Compatibilidade v2.0:** manter shims temporários com `vim.deprecate()` para chaves/comandos v1 (`openai_params`, `ChatOllamaRun`, etc.) durante 1 ciclo minor.
- **Qualidade & Repo Hygiene:** formatar com StyLua (`.stylua.toml`), passar no Selene e testes headless `mini.test`, usar Conventional Commits e **nunca** deixar arquivos `Icon\r` ou `.DS_Store` no repositório.

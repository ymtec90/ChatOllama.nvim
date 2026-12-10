# ChatOllama.nvim

[![Made with Lua](https://img.shields.io/badge/Made%20with%20Lua-blueviolet.svg?style=for-the-badge&logo=lua)](https://www.lua.org/)
[![Neovim >= 0.10](https://img.shields.io/badge/Neovim-%3E%3D%200.10-57A143?style=for-the-badge&logo=neovim)](https://neovim.io/)

> 🌐 **Language:** **English** | [Português (PT-BR)](docs/README.pt-BR.md)

`ChatOllama.nvim` v2.2 is a **zero-dependency, 100% offline-first modular harness and low-footprint Code Agent for Neovim (`>= 0.10.0`)**, built natively around the local [Ollama](https://ollama.com/) HTTP API and calibrated for **Liquid AI** edge models (`LFM3`, `LFM2.5-embedding`, `d1` / `LFM2.5-encoder`), now including native **Context Basket**, **Persistent Project Memory**, **PM / Tech Lead Personas**, **Project-Scope RAG**, and a public **Extension API** with an optional **[pm-agent.nvim](https://github.com/ymtec90/pm-agent.nvim) bridge**.

- **Zero Mandatory Dependencies:** `nui.nvim`, `plenary.nvim`, and `telescope.nvim` have been completely removed from the core (`snacks.picker`, `fzf-lua`, and `telescope.nvim` remain optional `vim.ui.select` adapters).
- **100% Offline-First:** zero external runtime network requests (remote prompt fetching has been retired); every prompt template ships inside the repository.
- **Native Neovim `>= 0.10` Architecture:** `vim.system()` with NDJSON streaming, `vim.api.nvim_open_win`, `vim.api.nvim_buf_set_extmark`, `vim.diagnostic`, and `vim.ui.select` / `vim.ui.input`.
- **Empirical Footprint (`setup()`):** ~`9.4 ms` lazy startup and `~244 KB` Lua memory delta (target budget: `< 15 ms` and `< 15 MB`).

---

## Table of Contents

- [History & Fork from `ChatGPT.nvim`](#history--fork-from-chatgptnvim)
- [Prerequisites](#prerequisites)
- [Installation & Configuration](#installation--configuration)
  - [`lazy.nvim`](#lazynvim)
  - [Built-in Neovim (No Plugin Manager)](#built-in-neovim-no-plugin-manager)
  - [Full `setup()` Reference](#full-setup-reference)
- [Usage, Commands & Keymaps](#usage-commands--keymaps)
- [Liquid AI Orchestration, Prompts & Code Agent](#liquid-ai-orchestration-prompts--code-agent)
- [Plugin Structure & Architecture](#plugin-structure--architecture)
- [Target Hardware Profile & Modern Laptop Comparisons](#target-machine-characteristics--modern-laptop-comparisons)
- [v2.x Roadmap Status](#v2x-roadmap-status)
- [Contributing](#contributing)
- [Credits & Acknowledgments](#credits--acknowledgments)

---

## History & Fork from `ChatGPT.nvim`

`ChatOllama.nvim` originated as a direct fork of [ChatGPT.nvim](https://github.com/jackMort/ChatGPT.nvim) by [jackMort](https://github.com/jackMort), initially adapted to point OpenAI-style endpoints at a local Ollama daemon (`http://127.0.0.1:11434`).

While the **v1** codebase made local Q&A possible, it inherited design assumptions made for cloud APIs and Neovim 0.8/0.9:

| Area | Legacy v1 (Inherited from `ChatGPT.nvim`) | Architectural Refactor v2.0 |
| :--- | :--- | :--- |
| **Dependencies** | Mandatory `nui.nvim`, `plenary.nvim`, `telescope.nvim` | **0 mandatory plugins** (`vim.system`, `vim.ui.*`, native extmarks/Markdown) |
| **Inference Transport** | Hardcoded `/v1/*` OpenAI compatibility + dummy auth + `plenary.job` | **Native Ollama API** (`/api/chat`, `/api/embed`, `/api/tags`, `/api/ps`, `/api/show`, `keep_alive = 0`) + pluggable `openai_compat` & `decision` adapters |
| **Privacy & Prompts** | Runtime `curl` fetch of `awesome-chatgpt-prompts` + static `actions.json` | **21 built-in Markdown + YAML templates**, 3 precedence layers, copy-on-write, `BufWritePost` hot-reload |
| **Telemetry** | USD cost table (`davinci = 0.000002`) in `tokens.lua` | **Local edge winbar telemetry**: `[preset] · model · ctx X/Y · tok/s · RAM ~Z GB` |
| **Editing & Code Agent** | 4-window rigid `nui.layout` + legacy window/buffer APIs | **Inline extmark diff** with atomic `u` undo + **6-tool Code Agent** (`max_steps = 5`), 3-level security gate, and proportional `Context Budget` |
| **Hardware Awareness** | No CPU thread, batch, context, or RAM controls | Dedicated **`edge_8gb` (`hackintosh_i5_7300u_8gb`)** and **`balanced_16gb`** presets + `:checkhealth chatollama` |

---

## Prerequisites

- **Neovim `>= 0.10.0`** (`>= 0.12.0` if using the built-in `vim.pack` package manager)
- **`curl`** available in `$PATH` (used as the HTTP transport invoked by `vim.system()`)
- **[Ollama](https://ollama.com/)** installed and running locally at `http://127.0.0.1:11434`
- **Optional:**
  - [`ripgrep`](https://github.com/BurntSushi/ripgrep) (`rg`) for fast `@search:` and `search_grep` execution (gracefully falls back to `grep -rnI`)
  - `git` for repository context and safe `git status` / `git diff` agent inspection
  - Local Liquid AI models pulled in Ollama:

```bash
# Required core generator model (~1.1 GB on disk, fits well inside 8 GB RAM hosts)
ollama pull lfm3:1.7b-q4_K_M

# Optional: on-demand semantic embeddings for Level B / Level A @search:<query>
ollama pull lfm2.5-embedding:350m
```

On constrained 8 GB / 15W laptops, export these recommended Ollama server variables before starting `ollama serve`:

```bash
export OLLAMA_KV_CACHE_TYPE=q8_0
export OLLAMA_FLASH_ATTENTION=1
export OLLAMA_MAX_LOADED_MODELS=1
export OLLAMA_NUM_PARALLEL=1
```

---

## Installation & Configuration

### `lazy.nvim`

Minimal setup (defaults automatically to the `edge_8gb` preset):

```lua
{
  "ymtec90/ChatOllama.nvim",
  cmd = { "ChatOllama" },
  keys = {
    { "<leader>cc", "<cmd>ChatOllama chat<CR>", desc = "ChatOllama: Chat Sidebar" },
    { "<leader>ca", "<cmd>ChatOllama agent<CR>", desc = "ChatOllama: Code Agent" },
    { "<leader>ce", "<cmd>ChatOllama edit<CR>", mode = { "n", "v" }, desc = "ChatOllama: Inline Edit" },
    { "<leader>cr", "<cmd>ChatOllama run<CR>", mode = { "n", "v" }, desc = "ChatOllama: Run Prompt" },
  },
  config = function()
    require("chatollama").setup({
      preset = "edge_8gb", -- alias: "hackintosh_i5_7300u_8gb" | "balanced_16gb" | "custom"
    })
  end,
}
```

### Built-in Neovim (No Plugin Manager)

Because `ChatOllama.nvim` has **zero plugin dependencies**, you can install it directly with Neovim's built-in tooling:

#### Option A: Neovim `0.12+` (`vim.pack`)

Add the following to your `init.lua`:

```lua
vim.pack.add({
  "https://github.com/ymtec90/ChatOllama.nvim",
})

require("chatollama").setup({
  preset = "edge_8gb",
})
```

#### Option B: Neovim `0.10+` (Native `packpath`)

Clone the repository into Neovim's native `start` package directory (`stdpath("data")/site/pack/plugins/start/`):

```bash
git clone --depth=1 https://github.com/ymtec90/ChatOllama.nvim \
  ~/.local/share/nvim/site/pack/plugins/start/ChatOllama.nvim
```

Or install into `opt/` for manual/on-demand loading:

```bash
git clone --depth=1 https://github.com/ymtec90/ChatOllama.nvim \
  ~/.local/share/nvim/site/pack/plugins/opt/ChatOllama.nvim
```

Then configure in `init.lua`:

```lua
-- Only needed if cloned into `pack/*/opt/`:
-- vim.cmd.packadd("ChatOllama.nvim")

require("chatollama").setup({
  preset = "edge_8gb",
})
```

### Full `setup()` Reference

```lua
require("chatollama").setup({
  preset = "edge_8gb", -- "edge_8gb" | "hackintosh_i5_7300u_8gb" | "balanced_16gb" | "custom"
  low_power = false,   -- When true on edge_8gb, lowers num_ctx from 4096 to 2048

  providers = {
    default = "ollama",
    ollama = {
      base_url = "http://127.0.0.1:11434",
      timeout_ms = 60000,
    },
    openai_compat = {
      base_url = "http://127.0.0.1:8080",
      timeout_ms = 60000,
    },
    decision = {
      enabled = false, -- Opt-in local sidecar for d1 / LFM2.5-encoder (Level A)
      provider = "decision",
      base_url = "http://127.0.0.1:11435",
      timeout_ms = 10000,
    },
  },

  models = {
    chat = { model = "lfm3:1.7b-q4_K_M", temperature = 0.2 },
    edit = { model = "lfm3:1.7b-q4_K_M", temperature = 0.1 },
    agent = { model = "lfm3:1.7b-q4_K_M", temperature = 0.15 },
    embed = { model = "lfm2.5-embedding:350m", enabled = false },
    router = { model = "d1-omni:600m", enabled = false },
  },

  agent = {
    max_steps = 5,
    rag = {
      auto_index = false, -- Strictly on-demand when @search:<query> or :ChatOllama rag index runs
      project_max_files = 25,
      project_max_chunks = 80,
      batch_size = 20,
    },
    shell_policy = {
      confirm = true,
      allowlist = { "git status", "git diff" },
      denylist = { "rm -rf", "sudo", "mkfs", "dd if=" },
    },
  },

  basket = {
    max_files = 8,
    max_lines_per_file = 150,
    auto_attach = false, -- Set true to attach @basket automatically when non-empty
  },

  memory = {
    enabled = true,
    storage = "data", -- "data" (stdpath("data")/chatollama/sessions) | "workspace" (.chatollama/history.json)
    max_messages = 10,
    compress_chars = 12000,
    import_pm_agent_history = true, -- Auto-imports .pm-agent-history.json without modifying the original
  },

  integrations = {
    pm_agent = {
      legacy_commands = false, -- Opt-in :PMAgent, :PMReview, :PMAdd, :PMBasket, :PMProject, :PMAction aliases
      sync_basket = false,
    },
  },

  prompts = {
    enable_project_dir = false, -- Opt-in for <workspace>/.chatollama/prompts/
  },

  ui = {
    layout = "sidebar", -- "sidebar" | "float"
    width = 0.42,
    show_winbar = true,
    picker = "auto",    -- "auto" | "native" | "snacks" | "fzf-lua" | "telescope"
  },
})
```

---

## Usage, Commands & Keymaps

All workflows converge into the unified `:ChatOllama` command with contextual tab completion:

| Command | Description |
| :--- | :--- |
| `:ChatOllama` / `:ChatOllama chat [prompt]` | Toggle the Markdown sidebar or send a prompt directly |
| `:ChatOllama agent [prompt]` | Start a Code Agent session with workspace tools |
| `:[range]ChatOllama edit [instruction]` | Generate an inline extmark diff on selection or buffer |
| `:[range]ChatOllama run [template_id] [args]` | Execute a built-in/user/project Markdown prompt template |
| `:ChatOllama prompt <list\|new\|edit\|clone\|reset\|delete>` | Full in-editor prompt CRUD with copy-on-write and `BufWritePost` validation |
| `:ChatOllama preset [name]` | Inspect or switch active hardware preset at runtime |
| `:ChatOllama models` | Select active model via `/api/tags` (shows `[resident]`, checks `ram_budget_mb`, caps `num_ctx` via `/api/show`) |
| `:ChatOllama status` | Print preset, memory policy, `num_ctx`, `ram_budget_mb`, fallback level, and last `tok/s` |
| `:ChatOllama stop` | Cancel active generation and unload resident models (`keep_alive = 0`) across providers |
| `:ChatOllama basket [open\|add\|remove\|clear\|review\|import]` | Manage multi-file Context Basket (`@basket`) in a native float with token budget stats |
| `:ChatOllama pm [chat\|review\|basket\|action\|project]` | Tech Lead / PM workflows (`pm_tech_lead` persona, buffer/basket reviews, 5 PM actions, Project RAG) |
| `:ChatOllama persona [id\|list\|clear]` | Activate, list, or clear the active session persona (`@<id>` badge in winbar) |
| `:ChatOllama session [status\|load\|save\|clear\|compact\|import\|export]` | Manage persistent workspace sessions, `/compact` summaries, and `.pm-agent-history.json` import |
| `:ChatOllama rag [index\|status\|clear]` | Run on-demand batched project RAG indexing (`Level B/A`) or inspect/clear vector cache |
| `:checkhealth chatollama` | Inspect Neovim version, CPUs, RAM/swap, `OLLAMA_*` env vars, daemon health, memory & extensions |
| `:help chatollama` | Open built-in Vimdoc ([doc/chatollama.txt](doc/chatollama.txt)) |

### Sidebar & Inline Diff Keymaps

- **Sidebar (`ui/sidebar.lua`):** `<C-s>` (Normal/Insert) or `<CR>` (Normal) to submit (supports `@basket`, `@file:`, `@buffer`, `@selection`, `@lsp`, `@diagnostics`, `@project`, `@search:`, `/basket`, `/persona`, `/compact`, `/save`, `/clear`, `/stop`, `/agent`, `/chat`, `/preset`, and `<C-Space>` omnifunc completion), `<C-p>` / `<C-n>` prompt history, `gl` toggle docked/float (`80%×80%`), `gc` clear, `<C-c>` cancel, `q` close, `]c` / `[c` jump code blocks, `y` copy code block to `+` register.
- **Context Basket (`ui/basket.lua`):** `dd` remove file line, `a` add source buffer, `c` clear basket, `<CR>` confirm and review `@basket`, `q` / `<Esc>` close.
- **Inline Diff (`ui/diff.lua`):** `a` accept current hunk, `A` accept all hunks (atomic `u` undo via `nvim_buf_set_lines`), `r` reject, `d` toggle unified diff view, `]h` / `[h` navigate hunks, `e` refine instruction.

Suggested WhichKey registration:

```lua
wk.add({
  { "<leader>c", group = "ChatOllama" },
  { "<leader>cc", "<cmd>ChatOllama chat<CR>", desc = "Chat Sidebar" },
  { "<leader>ca", "<cmd>ChatOllama agent<CR>", desc = "Code Agent" },
  { "<leader>ce", "<cmd>ChatOllama edit<CR>", desc = "Inline Edit", mode = { "n", "v" } },
  { "<leader>cr", "<cmd>ChatOllama run<CR>", desc = "Run Prompt Template", mode = { "n", "v" } },
  { "<leader>cp", "<cmd>ChatOllama prompt list<CR>", desc = "Manage Prompts" },
  { "<leader>cb", "<cmd>ChatOllama basket<CR>", desc = "Context Basket" },
  { "<leader>ct", "<cmd>ChatOllama pm chat<CR>", desc = "PM / Tech Lead" },
  { "<leader>cm", "<cmd>ChatOllama models<CR>", desc = "Select Model" },
  { "<leader>cs", "<cmd>ChatOllama status<CR>", desc = "Status & Telemetry" },
})
```

### `pm-agent.nvim` Integration & Extension API (`v2.2.0`)

`ChatOllama.nvim` v2.2.0 natively incorporates the 4 core workflows of [pm-agent.nvim](https://github.com/ymtec90/pm-agent.nvim) without `nui.nvim` or `plenary.nvim`, calibrated to `edge_8gb`:

- **Context Basket (`@basket`):** Accumulate workspace-confined files across buffers, inspect lines/KB/tokens against the 40% `num_ctx` budget in `ui/basket.lua`, and send them together.
- **Persistent Project Memory:** Saves per-workspace sessions cleanly under `stdpath("data")/chatollama/sessions/` (keeping `git status` clean), supports sliding-window trimming + `/compact`, and automatically imports `.pm-agent-history.json` non-destructively.
- **PM / Tech Lead Personas:** 6 built-in English templates in `prompts/persona/` (`pm_tech_lead`, `pm_code_review`, `pm_architecture`, `pm_task_breakdown`, `pm_tdd_planning`, `pm_tech_debt`) that reply in the user's language and can be customized via copy-on-write (`:ChatOllama prompt edit`).
- **Extension API & Optional Bridge:** External plugins can call `require("chatollama").register_extension({ name, prompts_dir, personas, context_sources, subcommands, on_health })`, and setting `integrations.pm_agent.legacy_commands = true` enables opt-in `:PMAgent`, `:PMReview`, `:PMAdd`, `:PMBasket`, `:PMProject`, and `:PMAction` aliases.

---

## Liquid AI Orchestration, Prompts & Code Agent

- **Graceful 3-Level Degradation (`LFM3` + `LFM2.5-embedding` + `d1` / `LFM2.5-encoder`):**
  - **Level A (Full Pipeline):** `d1` / `LFM2.5-encoder` (via opt-in `providers.decision`) routes intent (`chat`/`agent`/`edit`) and filters MVP tools; `LFM2.5-embedding` handles `@search:` on demand; `LFM3` executes generation/edits.
  - **Level B (On-Demand Embeddings):** deterministic Lua intent heuristic + on-demand in-memory cosine RAG (`LFM2.5-embedding` via `/api/embed`).
  - **Level C (Single Generator — `edge_8gb` Default):** `LFM3` (or any configured Ollama model) with zero model swapping, using `rg`/`grep` + `vim.diagnostic` + `@refs`.
- **Memory Policy (`single_active`):** when switching between `embed`, `router`, and `chat`/`agent`/`edit`, the orchestrator checks `/api/ps`, unloads prior models (`keep_alive = 0`) on their owning provider, and updates the winbar (`[unloading ... -> loading ...]`).
- **4-Layer Prompt Catalog (`prompts/`):** resolves `builtin` → `extension` → `user` (`stdpath("config")/chatollama/prompts/`) → `project` (opt-in `.chatollama/prompts/`) with automatic copy-on-write when editing builtins/extensions and instant hot-reload on save (`BufWritePost`).
- **Code Agent Safety & Context Budget:**
  - **Closed 6-tool MVP set:** `read_file` (150 lines / 6 KB), `search_grep` (30 matches), `list_files` (depth `<= 3`, 80 entries), `diagnostics_lsp` (25 diagnostics), `edit_buffer_diff` (preview + native `u` undo), `run_shell` (`15s` timeout, `4 KB` head+tail truncation).
  - **3-level security gate:** workspace-confined reads with realpath anti-traversal/symlink checks (Level 1), explicit diff preview (Level 2), and interactive shell confirmation enforcing an unbypassable destructive `denylist` plus hardened `allowlist` argument validation (Level 3).
  - **Proportional Context Budget (`num_ctx`):** ~`20%` system + tool schemas, ~`40%` `@refs` + tool outputs, ~`20%` chronological sliding-window history, ~`20%` reserved output (`max_output_tokens`).

---

## Plugin Structure & Architecture

```text
.
├── .github/
│   ├── dependabot.yml               # Weekly GitHub Actions dependency updates
│   ├── PULL_REQUEST_TEMPLATE.md     # Preset + :checkhealth + QA checklist
│   └── workflows/
│       ├── ci.yml                   # StyLua, Selene, LuaLS, repo-hygiene, Linux/macOS mini.test matrix
│       └── release.yml              # Release Please + headless :helptags Vimdoc check
├── doc/
│   └── chatollama.txt               # Native Vimdoc documentation (:help chatollama)
├── docs/
│   ├── PRD.md                       # Normative v2.0 Product Requirements Document
│   └── README.pt-BR.md              # Portuguese documentation
├── plugin/
│   └── chatollama.lua               # Lazy command registration (:ChatOllama)
├── prompts/                         # 27 offline Markdown + YAML frontmatter templates
│   ├── agent/                       # agent_coder, agent_debugger, architecture_reviewer
│   ├── coding/                      # fix_bugs, add_tests, explain_code, refactor_minimal, pr_reviewer, ...
│   ├── diagnostics/                 # fix_diagnostic, fix_diagnostics, explain_diagnostic
│   ├── persona/                     # pm_tech_lead, pm_code_review, pm_architecture, pm_task_breakdown, pm_tdd_planning, pm_tech_debt
│   └── writing/                     # commit_message, summarize, translate, grammar_correction, keywords
├── lua/chatollama/
│   ├── init.lua                     # Public setup(), highlights, hot-reload hook, Extension & Lua API
│   ├── config.lua                   # Schema v2.x, preset deep-merge & runtime preset switching
│   ├── commands.lua                 # :ChatOllama subcommand router, template runner, tab completion
│   ├── extensions.lua               # Extension registry (prompts_dir, personas, @sources, subcommands, health)
│   ├── health.lua                   # :checkhealth chatollama (CPU, RAM/swap, env vars, Ollama, memory, extensions)
│   ├── presets/                     # edge_8gb (alias hackintosh_i5_7300u_8gb), balanced_16gb, custom
│   ├── providers/                   # Contract orchestrator (single_active/unload_all) + ollama, openai_compat, decision
│   ├── prompts/                     # Pure-Lua YAML frontmatter parser, 4-layer store (CoW + BufWritePost), CRUD editor
│   ├── memory/                      # Persistent per-workspace JSON sessions, /compact & .pm-agent-history.json import
│   ├── integrations/                # Optional zero-dep pm-agent.nvim bridge (opt-in :PM* aliases & basket import)
│   ├── context/                     # @refs + @basket resolver, Context Budget packer, LSP, project detection, RAG
│   ├── agent/                       # Step loop (max_steps = 5, loop guard), 3-level policy & 6 isolated tools
│   └── ui/                          # Zero-dep Markdown sidebar, native basket float, inline extmark diff, winbar, picker
└── tests/                           # 156 headless mini.test specs, vim.system mocks, prompt & hygiene validators
```

### Runtime Request Flow

1. `:ChatOllama` (in [plugin/chatollama.lua](plugin/chatollama.lua)) dispatches lazily to [commands.lua](lua/chatollama/commands.lua) or [ui/sidebar.lua](lua/chatollama/ui/sidebar.lua).
2. In Agent mode, [agent/loop.lua](lua/chatollama/agent/loop.lua) calls `route_intent_async` (`d1` via [providers/decision.lua](lua/chatollama/providers/decision.lua) in Level A, or Lua heuristics in Levels B/C) while keeping a cancel handle.
3. [context/init.lua](lua/chatollama/context/init.lua) resolves `@basket`, `@buffer`, `@selection`, `@file:`, `@lsp`, `@diagnostics`, `@project`, extension `@sources`, and async `@search:` (using on-demand vector search in [context/rag.lua](lua/chatollama/context/rag.lua) or `rg`/`grep` fallback), then [context/budget.lua](lua/chatollama/context/budget.lua) packs messages strictly within `num_ctx`.
4. [providers/init.lua](lua/chatollama/providers/init.lua) enforces `single_active` or `coexist_embed` via `/api/ps` and `keep_alive = 0` unloads, then streams NDJSON chunks through `vim.system()` (`curl`) and updates [ui/winbar.lua](lua/chatollama/ui/winbar.lua).
5. Tool calls pass through [agent/policy.lua](lua/chatollama/agent/policy.lua) (auto read-only vs. [ui/diff.lua](lua/chatollama/ui/diff.lua) preview vs. explicit shell prompt) until completion or `max_steps`.

---

## Target Machine Characteristics & Modern Laptop Comparisons

`ChatOllama.nvim` v2.0 was engineered against a strict entry-level baseline so that modern systems benefit from extra headroom rather than masking bloat:

### Baseline Target Machine (`edge_8gb` / Alias `hackintosh_i5_7300u_8gb`)

- **OS:** Hackintosh macOS Sequoia (`x86_64`)
- **CPU:** Intel Core **`i5-7300U`** (Kaby Lake-U · **2 physical cores / 4 HT threads** · 2.6 GHz base / 3.5 GHz boost · 3 MB L3 · **AVX2/FMA** · **15W TDP**)
- **Graphics:** Intel HD Graphics 620 sharing system RAM (no CUDA or Apple Metal acceleration → **100% CPU-only AVX2 inference**)
- **RAM:** **8 GB** total (~3.5–4.5 GB consumed at idle by macOS + editor + LSP, leaving ~3.5–4.0 GB before aggressive compression/SSD swap)

Every default inside [edge_8gb.lua](lua/chatollama/presets/edge_8gb.lua) exists to avoid **AVX2/Hyper-Threading contention**, **15W thermal throttling**, and **swap thrashing**:

| Parameter | `edge_8gb` Value | Why It Matters on `i5-7300U` / 8 GB RAM |
| :--- | :--- | :--- |
| `num_thread` | **`2`** | Matches physical core count (`2C`). Using 3–4 threads activates HT under heavy AVX2 matrix math, causing L3/port contention, fast 15W throttling, and Neovim/macOS UI stutter. |
| `num_batch` | **`64`** | Smooths prompt-eval power spikes and thermal ramp in thin 15W chassis. |
| `num_ctx` | **`4096`** (`2048` in `low_power`) | Bounds KV cache allocation while leaving room for 1–2 files + tool outputs. |
| `max_output_tokens` | **`768`** | Keeps CPU-only turns snappy and thermally bounded. |
| `memory_policy` | **`"single_active"`** | Explicitly unloads the previous model (`keep_alive = 0`) before loading `embed`, `router`, or `chat`. |
| `ram_budget_mb` | **`2200`** | Warns before selecting/running models `> 2.2 GB` (e.g., 7B/8B checkpoints) that trigger macOS swap. |
| `keep_alive` | **`"45s"`** | Quickly returns memory to macOS, LSP servers, and Neovim once a turn finishes. |
| `agent.max_steps` | **`5`** | Caps autonomous CPU-bound turns; pairs with `rag.auto_index = false` for zero background CPU burn. |

### How It Compares Across Modern Laptops

> [!NOTE]
> Baseline architecture targets `< 2.5 s` TTFT and `8–15 tok/s` for `LFM3` ~1.7B `Q4_K_M` on the `i5-7300U`. Throughput numbers below for newer laptops are **indicative estimates** for Q4 local models (`LFM3` ~1.7B–3B class), since exact speeds depend on chassis cooling, memory bandwidth, and Ollama build.

| Machine Class | Memory & Compute | Recommended Preset | Liquid AI Level | Recommended Overrides / Behavior | Indicative Q4 `tok/s` (1.7B–3B) |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **Baseline: Intel `i5-7300U` Hackintosh (macOS Sequoia)** | 2C/4T AVX2 (15W), 8 GB RAM, CPU-only | `edge_8gb` (`hackintosh_i5_7300u_8gb`) | **Level C** (or **B** on demand) | Defaults (`num_thread = 2`, `num_ctx = 4096`, `single_active`, `ram_budget_mb = 2200`). Use `low_power = true` (`2048` ctx) on battery. | ~8–15 tok/s |
| **Entry Apple Silicon (`M1` / `M2` / `M3`, 8 GB)** | Unified RAM + Metal GPU (`~68–100 GB/s`), fanless/lightweight | `edge_8gb` | **Level B** (`single_active`) | Keep `memory_policy = "single_active"` and `ram_budget_mb = 2200–3000` because 8 GB Unified Memory is shared with macOS/GPU; Metal automatically accelerates Ollama without CPU-thread tuning. | ~45–80 tok/s |
| **Modern x86 Ultrabook (`Core Ultra 5/7` or `Ryzen 5/7 7040/8040`, 16 GB)** | 6–14 cores, AVX2/iGPU, 16 GB RAM | `balanced_16gb` | **Level B** or **Level A** | Uses `coexist_embed` (`embed` stays resident with `chat`), `num_ctx = 8192`, `num_batch = 256`, `keep_alive = "5m"`, `ram_budget_mb = 8192`, `max_steps = 10`. | ~20–40 tok/s (CPU) |
| **Apple Silicon Pro / Max (`M2/M3/M4 Pro`, 16–36 GB)** | High-bandwidth Metal GPU (`150–400 GB/s`), 16–36 GB RAM | `balanced_16gb` or `custom` | **Level A** | Can run `LFM3` + `LFM2.5-embedding` + `d1` encoder smoothly together, or raise `num_ctx` to `8192–16384` and use larger local coding checkpoints (`ram_budget_mb = 12288+`). | ~70–130+ tok/s |
| **Discrete-GPU Laptop (`RTX 4060 / 4070`, 8 GB VRAM, 16–32 GB RAM)** | Dedicated CUDA/Vulkan VRAM (`~256 GB/s`), 16–32 GB RAM | `balanced_16gb` or `custom` | **Level A** | Full VRAM offload makes `LFM3`, `LFM2.5-embedding`, and `d1` nearly instantaneous (`< 300 ms` TTFT); increase `num_ctx` and `max_output_tokens = 1536–2048`. | ~90–150+ tok/s |

---

## v2.x Roadmap Status

All architectural milestones defined in [docs/PRD.md](docs/PRD.md) are complete:

| Phase | Scope | Status |
| :--- | :--- | :---: |
| **Specification** | Full v2.0 PRD ([docs/PRD.md](docs/PRD.md)) + multi-agent dev-kit ([chatollama-v2](.agents/plugins/chatollama-v2/README.md)) | ✅ Done |
| **Phase 0** | Repo hygiene (`Icon\r` removal), `ci.yml` (`StyLua`, `Selene`, `LuaLS`, `mini.test`), and `release.yml` | ✅ Done |
| **Phase 1** | v2.0 `config.lua`, `edge_8gb` (`hackintosh_i5_7300u_8gb`), `:checkhealth chatollama`, native Ollama API (`vim.system()`) | ✅ Done |
| **Phase 2** | 21 offline Markdown + YAML prompts in 3 layers, `actions.json` migration, copy-on-write, `BufWritePost` hot-reload | ✅ Done |
| **Phase 3** | Zero-dependency native UI (Markdown sidebar, inline extmark diff + undo, telemetry winbar, `vim.ui.select`) & `:ChatOllama` | ✅ Done |
| **Phase 4** | Low-footprint Code Agent (`max_steps = 5`), 6 closed MVP tools, 3-level security gate, proportional `Context Budget` | ✅ Done |
| **Phase 5** | Liquid AI orchestration (`LFM2.5-embedding`, `decision` `d1`/`LFM2.5-encoder`, Levels A/B/C), v1 shims, Vimdoc & `v2.0.0` release | ✅ Done |
| **Phase 6 (`v2.2.0`)** | Hybrid `pm-agent.nvim` integration: Context Basket (`@basket`), Persistent Project Memory, 6 PM/Tech Lead Personas, Project RAG, Extension API & optional bridge | ✅ Done |

---

## Contributing

Contributions are welcome and follow the normative invariants in [docs/PRD.md](docs/PRD.md) and [AGENTS.md](.agents/plugins/chatollama-v2/rules/AGENTS.md):

1. **Zero Mandatory Dependencies & Modern APIs:** do not introduce `nui.nvim`, `plenary.nvim`, `telescope.nvim`, `vim.loop`, `nvim_buf_set_option`, or `nvim_win_set_option`.
2. **100% Offline-First:** never add external HTTP/HTTPS calls to default runtime flows (non-local endpoints must be strictly opt-in and disabled by default).
3. **Formatting, Linting & Tests:** run all local checks before opening a Pull Request:

```bash
bash tests/check_hygiene.sh
stylua --check lua tests plugin
selene lua tests plugin
lua-language-server --check=lua --checklevel=Warning --configpath="$PWD/.luarc.json"
nvim --headless -u NONE -l tests/validate_prompts.lua
nvim --headless --noplugin -u tests/minimal_init.lua -c "lua MiniTest.run()" -c "qa!"
nvim --headless -u NONE -c "helptags doc" -c "qa!" && rm -f doc/tags
```

4. **Commits & PR Template:** use **Conventional Commits** (`feat:`, `fix:`, `docs:`, `refactor!:`, `chore:`) and fill in the tested preset + `:checkhealth chatollama` output in [.github/PULL_REQUEST_TEMPLATE.md](.github/PULL_REQUEST_TEMPLATE.md). Avoid leaving macOS `.DS_Store` or `Icon\r` files.

---

## Credits & Acknowledgments

This project started as a fork of the remarkable [ChatGPT.nvim](https://github.com/jackMort/ChatGPT.nvim) created by [jackMort](https://github.com/jackMort).

The original UI ergonomics and workflow inspiration helped establish the foundation that evolved into **ChatOllama.nvim** — now rebuilt around a 100% local, privacy-first, edge-efficient architecture powered by [Ollama](https://ollama.com/) and [Liquid AI](https://www.liquid.ai/). If you appreciate the original inspiration, please consider starring (⭐) [ChatGPT.nvim](https://github.com/jackMort/ChatGPT.nvim)!

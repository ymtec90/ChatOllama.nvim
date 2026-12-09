# ChatOllama.nvim

[![Made with Lua](https://img.shields.io/badge/Made%20with%20Lua-blueviolet.svg?style=for-the-badge&logo=lua)](https://www.lua.org/)
[![Neovim >= 0.10](https://img.shields.io/badge/Neovim-%3E%3D%200.10-57A143?style=for-the-badge&logo=neovim)](https://neovim.io/)

> 🌐 **Idioma:** [Read in English](../README.md) | **Português (PT-BR)**

O `ChatOllama.nvim` v2.0 é um **harness modular e Code Agent de baixo footprint para Neovim (`>= 0.10.0`), 100% offline-first e com zero dependências obrigatórias**, integrado nativamente à API HTTP local do [Ollama](https://ollama.com/) e calibrado para os modelos edge da **Liquid AI** (`LFM3`, `LFM2.5-embedding`, `d1` / `LFM2.5-encoder`).

- **Zero Dependências Obrigatórias:** `nui.nvim`, `plenary.nvim` e `telescope.nvim` foram removidos do núcleo (`snacks.picker`, `fzf-lua` e `telescope.nvim` seguem apenas como adaptadores opcionais do `vim.ui.select`).
- **100% Offline-First:** zero requisições de rede externas em runtime (o fetch remoto de prompts foi aposentado); todos os templates residem dentro do repositório.
- **Arquitetura Nativa Neovim `>= 0.10`:** `vim.system()` com streaming NDJSON, `vim.api.nvim_open_win`, `vim.api.nvim_buf_set_extmark`, `vim.diagnostic` e `vim.ui.select` / `vim.ui.input`.
- **Pegada Medida (`setup()`):** ~`9,4 ms` de startup lazy e `~244 KB` de delta em memória Lua (meta: `< 15 ms` e `< 15 MB`).

---

## Sumário

- [Histórico & Fork do `ChatGPT.nvim`](#histórico--fork-do-chatgptnvim)
- [Pré-requisitos](#pré-requisitos)
- [Instalação & Configuração](#instalação--configuração)
  - [`lazy.nvim`](#lazynvim)
  - [Forma Built-in do Neovim (Sem Gerenciador de Plugins)](#forma-built-in-do-neovim-sem-gerenciador-de-plugins)
  - [Referência Completa do `setup()` & Shims v1](#referência-completa-do-setup--shims-v1)
- [Uso, Comandos & Atalhos](#uso-comandos--atalhos)
- [Orquestração Liquid AI, Prompts & Code Agent](#orquestração-liquid-ai-prompts--code-agent)
- [Estrutura e Funcionamento do Plugin](#estrutura-e-funcionamento-do-plugin)
- [Características da Máquina Alvo & Comparativos com Notebooks Atuais](#características-da-máquina-alvo--comparativos-com-notebooks-atuais)
- [Status do Roadmap v2.0](#status-do-roadmap-v20)
- [Orientações de Contribuição](#orientações-de-contribuição)
- [Créditos e Agradecimentos](#créditos-e-agradecimentos)

---

## Histórico & Fork do `ChatGPT.nvim`

O `ChatOllama.nvim` nasceu como um fork direto do [ChatGPT.nvim](https://github.com/jackMort/ChatGPT.nvim), criado por [jackMort](https://github.com/jackMort), inicialmente adaptado para apontar endpoints OpenAI-compatible para um daemon Ollama local (`http://127.0.0.1:11434`).

Embora a linha **v1** tenha viabilizado Q&A local, ela carregava padrões herdados de APIs pagas em nuvem e versões antigas do Neovim:

| Área | Legado v1 (Herdado do `ChatGPT.nvim`) | Refatoração Arquitetural v2.0 |
| :--- | :--- | :--- |
| **Dependências** | Exigia `nui.nvim`, `plenary.nvim`, `telescope.nvim` | **0 plugins obrigatórios** (`vim.system`, `vim.ui.*`, extmarks/Markdown nativos) |
| **Transporte** | Hardcoded em `/v1/*` + dummy auth + `plenary.job` | **API nativa Ollama** (`/api/chat`, `/api/embed`, `/api/tags`, `/api/ps`, `/api/show`, `keep_alive = 0`) + `openai_compat` e `decision` |
| **Privacidade & Prompts** | Download via `curl` do `awesome-chatgpt-prompts` + `actions.json` estático | **21 templates embutidos em Markdown + YAML**, 3 camadas, copy-on-write e hot-reload `BufWritePost` |
| **Telemetria** | Tabela em dólares (`davinci = 0.000002`) em `tokens.lua` | **Winbar edge local**: `[preset] · modelo · ctx X/Y · tok/s · RAM ~Z GB` |
| **Edição & Code Agent** | `nui.layout` rígido com 4 janelas + APIs depreciadas | **Diff inline com extmarks** e undo atômico `u` + **Code Agent de 6 tools MVP** (`max_steps = 5`), gate em 3 níveis e `Context Budget` |
| **Gestão de Hardware** | Sem controle de threads, batch, contexto ou RAM | Presets **`edge_8gb` (`hackintosh_i5_7300u_8gb`)** e **`balanced_16gb`** + `:checkhealth chatollama` |

---

## Pré-requisitos

- **Neovim `>= 0.10.0`** (`>= 0.12.0` caso utilize `vim.pack` nativo)
- **`curl`** no `$PATH` (transporte HTTP invocado pelo `vim.system()`)
- **[Ollama](https://ollama.com/)** instalado e executando localmente em `http://127.0.0.1:11434`
- **Opcionais:**
  - [`ripgrep`](https://github.com/BurntSushi/ripgrep) (`rg`) para `@search:` e `search_grep` rápidos (faz fallback automático para `grep -rnI`)
  - `git` para detecção do projeto e inspeção segura via `git status` / `git diff`
  - Modelos Liquid AI baixados no Ollama:

```bash
# Modelo gerador principal (~1,1 GB em disco, ideal para máquinas de 8 GB)
ollama pull lfm3:1.7b-q4_K_M

# Opcional: embeddings sob demanda para @search:<query> (Níveis B e A)
ollama pull lfm2.5-embedding:350m
```

Em notebooks restritos de 8 GB / 15W, recomenda-se exportar antes de iniciar `ollama serve`:

```bash
export OLLAMA_KV_CACHE_TYPE=q8_0
export OLLAMA_FLASH_ATTENTION=1
export OLLAMA_MAX_LOADED_MODELS=1
export OLLAMA_NUM_PARALLEL=1
```

---

## Instalação & Configuração

### `lazy.nvim`

Setup mínimo (adota o preset `edge_8gb` por padrão):

```lua
{
  "ymtec90/ChatOllama.nvim",
  cmd = { "ChatOllama" },
  keys = {
    { "<leader>cc", "<cmd>ChatOllama chat<CR>", desc = "ChatOllama: Chat Sidebar" },
    { "<leader>ca", "<cmd>ChatOllama agent<CR>", desc = "ChatOllama: Code Agent" },
    { "<leader>ce", "<cmd>ChatOllama edit<CR>", mode = { "n", "v" }, desc = "ChatOllama: Edição Inline" },
    { "<leader>cr", "<cmd>ChatOllama run<CR>", mode = { "n", "v" }, desc = "ChatOllama: Executar Prompt" },
  },
  config = function()
    require("chatollama").setup({
      preset = "edge_8gb", -- alias: "hackintosh_i5_7300u_8gb" | "balanced_16gb" | "custom"
    })
  end,
}
```

### Forma Built-in do Neovim (Sem Gerenciador de Plugins)

Como o `ChatOllama.nvim` v2.0 possui **zero dependências de plugins**, você pode instalá-lo diretamente com os recursos nativos do Neovim:

#### Opção A: Neovim `0.12+` (`vim.pack`)

Adicione ao seu `init.lua`:

```lua
vim.pack.add({
  "https://github.com/ymtec90/ChatOllama.nvim",
})

require("chatollama").setup({
  preset = "edge_8gb",
})
```

#### Opção B: Neovim `0.10+` (`packpath` nativo)

Clone o repositório no diretório nativo `start` do Neovim (`stdpath("data")/site/pack/plugins/start/`):

```bash
git clone --depth=1 https://github.com/ymtec90/ChatOllama.nvim \
  ~/.local/share/nvim/site/pack/plugins/start/ChatOllama.nvim
```

Ou instale em `opt/` para carregamento sob demanda:

```bash
git clone --depth=1 https://github.com/ymtec90/ChatOllama.nvim \
  ~/.local/share/nvim/site/pack/plugins/opt/ChatOllama.nvim
```

E configure no `init.lua`:

```lua
-- Necessário apenas se instalado em `pack/*/opt/`:
-- vim.cmd.packadd("ChatOllama.nvim")

require("chatollama").setup({
  preset = "edge_8gb",
})
```

### Referência Completa do `setup()` & Shims v1

```lua
require("chatollama").setup({
  preset = "edge_8gb", -- "edge_8gb" | "hackintosh_i5_7300u_8gb" | "balanced_16gb" | "custom"
  low_power = false,   -- Quando true no edge_8gb, reduz num_ctx de 4096 para 2048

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
      enabled = false, -- Adaptador opt-in local para d1 / LFM2.5-encoder (Nível A)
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
      auto_index = false, -- Estritamente sob demanda ao usar @search:<query>
    },
    shell_policy = {
      confirm = true,
      allowlist = { "git status", "git diff" },
      denylist = { "rm -rf", "sudo", "mkfs", "dd if=" },
    },
  },

  prompts = {
    enable_project_dir = false, -- Opt-in para <workspace>/.chatollama/prompts/
  },

  ui = {
    layout = "sidebar", -- "sidebar" | "float"
    width = 0.42,
    show_winbar = true,
    picker = "auto",    -- "auto" | "native" | "snacks" | "fzf-lua" | "telescope"
  },
})
```

> [!NOTE]
> Configurações e comandos v1 (`openai_params`, `openai_edit_params`, `:ChatOllamaActAs`, `:ChatOllamaRun`, `:ChatOllamaEditWithInstructions`, `:ChatOllamaCompleteCode` e métodos Lua legados) continuam ativos com `vim.deprecate()` durante o ciclo `v2.0` (remoção planejada na `v2.1.0`).

---

## Uso, Comandos & Atalhos

Todos os fluxos convergem no comando unificado `:ChatOllama` com autocompletar contextual:

| Comando | Descrição |
| :--- | :--- |
| `:ChatOllama` / `:ChatOllama chat [prompt]` | Abre/alterna a sidebar Markdown ou envia uma mensagem direta |
| `:ChatOllama agent [prompt]` | Inicia sessão do Code Agent com tools no workspace |
| `:[range]ChatOllama edit [instrução]` | Gera preview de diff inline com extmarks na seleção ou buffer |
| `:[range]ChatOllama run [template_id] [args]` | Executa um template Markdown (`builtin`, `user` ou `project`) |
| `:ChatOllama prompt <list\|new\|edit\|clone\|reset\|delete>` | CRUD in-editor de prompts com copy-on-write e validação `BufWritePost` |
| `:ChatOllama preset [nome]` | Exibe ou alterna o preset ativo em runtime |
| `:ChatOllama models` | Lista/seleciona modelos via `/api/tags`, verifica `ram_budget_mb` e limita `num_ctx` via `/api/show` |
| `:ChatOllama status` | Mostra preset, política de memória, `num_ctx`, orçamento RAM, fallback e último `tok/s` |
| `:ChatOllama stop` | Cancela geração ativa e descarrega modelos residentes (`keep_alive = 0`) em todos os provedores |
| `:checkhealth chatollama` | Inspeciona Neovim, núcleos físicos/lógicos, RAM/swap, variáveis `OLLAMA_*`, daemon e nível Liquid AI |
| `:help chatollama` | Abre a documentação Vimdoc nativa ([doc/chatollama.txt](../doc/chatollama.txt)) |

### Atalhos Principais

- **Sidebar (`ui/sidebar.lua`):** `<C-s>` (Normal/Insert) ou `<CR>` (Normal) envia (aceita `@file:`, `@buffer`, `@selection`, `@lsp`, `@diagnostics`, `@project`, `@search:`, `/clear`, `/stop`, `/agent`, `/chat`, `/preset` e `<C-Space>`), `<C-p>`/`<C-n>` histórico, `gl` alterna sidebar ↔ float (`80%×80%`), `gc` limpa, `<C-c>` cancela, `q` fecha, `]c`/`[c` navega blocos de código e `y` copia para o registro `+`.
- **Diff Inline (`ui/diff.lua`):** `a` aceita hunk atual, `A` aceita todos (undo atômico `u` via `nvim_buf_set_lines`), `r` rejeita, `d` alterna vista unified, `]h`/`[h` navega hunks, `e` refina instrução.

---

## Orquestração Liquid AI, Prompts & Code Agent

- **Degradação Graciosa em 3 Níveis:**
  - **Nível A (Pipeline Completo):** `d1` / `LFM2.5-encoder` (via `providers.decision` opt-in) classifica intenção e pré-filtra tools; `LFM2.5-embedding` indexa sob demanda; `LFM3` executa geração/edição.
  - **Nível B (Embeddings sob Demanda):** roteamento determinístico em Lua + busca vetorial em memória via `LFM2.5-embedding` (`/api/embed`).
  - **Nível C (Somente Gerador — Padrão `edge_8gb`):** `LFM3` (ou qualquer modelo Ollama) sem trocas em RAM, combinando `rg`/`grep` + LSP + `@refs`.
- **Política `single_active`:** verifica `/api/ps`, descarrega o modelo anterior (`keep_alive = 0`) no provedor correto antes de carregar o próximo e sinaliza na winbar (`[unloading ... -> loading ...]`).
- **6 Tools MVP Fechadas & Gate em 3 Níveis:** `read_file` (`150L/6KB`), `search_grep` (`30 matches`), `list_files` (`depth<=3`, `80` entradas), `diagnostics_lsp` (`25`), `edit_buffer_diff` (sempre preview + aprovação) e `run_shell` (`15s`, `4KB` cabeça+cauda, confirmação explícita, `denylist` intransponível e `allowlist` endurecida).
- **Orçamento de Contexto (`Context Budget`):** divisão proporcional dentro de `num_ctx` (~`20%` system+tools, ~`40%` `@refs`+outputs, ~`20%` histórico cronológico, ~`20%` reserva de saída).

---

## Estrutura e Funcionamento do Plugin

```text
.
├── .github/workflows/{ci,release}.yml  # CI (StyLua, Selene, LuaLS, mini.test) & Release Please + helptags
├── doc/chatollama.txt                  # Vimdoc nativo (:help chatollama)
├── docs/                               # PRD.md + README.pt-BR.md
├── plugin/chatollama.lua               # Registro mínimo lazy (:ChatOllama + shims v1)
├── prompts/{agent,coding,diagnostics,writing}/*.md  # 21 templates offline Markdown + YAML
├── lua/chatollama/
│   ├── init.lua, config.lua, commands.lua, health.lua
│   ├── presets/{edge_8gb,balanced_16gb,init}.lua
│   ├── providers/{init,ollama,openai_compat,decision}.lua
│   ├── prompts/{init,store,frontmatter,editor}.lua
│   ├── context/{init,budget,lsp,project,rag}.lua
│   ├── agent/{init,loop,policy,tools/*.lua}
│   └── ui/{sidebar,diff,winbar,picker}.lua
└── tests/                              # 140 casos headless mini.test + mocks de vim.system()
```

### Fluxo de Execução

1. `:ChatOllama` aciona de forma lazy o roteador em [commands.lua](../lua/chatollama/commands.lua) ou a interface em [sidebar.lua](../lua/chatollama/ui/sidebar.lua).
2. No modo Agent, [agent/loop.lua](../lua/chatollama/agent/loop.lua) executa `route_intent_async` (Nível A via `d1` ou heurística Lua B/C) preservando cancelamento em cascata.
3. [context/init.lua](../lua/chatollama/context/init.lua) coleta `@buffer`, `@selection`, `@file:`, `@lsp`, `@diagnostics`, `@project` e `@search:` assíncrono ([rag.lua](../lua/chatollama/context/rag.lua) ou `rg`/`grep`), e [budget.lua](../lua/chatollama/context/budget.lua) empacota dentro de `num_ctx`.
4. [providers/init.lua](../lua/chatollama/providers/init.lua) aplica `single_active`/`coexist_embed`, dispara streaming NDJSON via `vim.system()` (`curl`) e atualiza [winbar.lua](../lua/chatollama/ui/winbar.lua).
5. Chamadas de ferramenta passam por [policy.lua](../lua/chatollama/agent/policy.lua) (leitura confinada ao workspace, [diff.lua](../lua/chatollama/ui/diff.lua) com undo nativo, ou confirmação explícita de shell) até a resposta final ou `max_steps`.

---

## Características da Máquina Alvo & Comparativos com Notebooks Atuais

O `ChatOllama.nvim` v2.0 foi projetado tendo como linha de base um notebook de entrada real:

- **Sistema:** Hackintosh macOS Sequoia (`x86_64`)
- **CPU:** Intel Core **`i5-7300U`** (Kaby Lake-U · **2 núcleos físicos / 4 threads HT** · 2,6–3,5 GHz · 3 MB L3 · **AVX2/FMA** · **15W TDP**)
- **Gráficos / RAM:** Intel HD Graphics 620 compartilhada (**inferência 100% CPU-only AVX2**) e **8 GB RAM** (~3,5–4,5 GB ocupados pelo macOS Sequoia + editor em repouso, restando ~3,5–4,0 GB antes de acionar swap)

Por isso o preset [edge_8gb.lua](../lua/chatollama/presets/edge_8gb.lua) (`hackintosh_i5_7300u_8gb`) fixa `num_thread = 2` (evitando contenção AVX2/L3 do Hyper-Threading e throttling térmico em 15W), `num_batch = 64`, `num_ctx = 4096` (`2048` em `low_power`), `max_output_tokens = 768`, `memory_policy = "single_active"` com `keep_alive = 0`, `ram_budget_mb = 2200`, `keep_alive = "45s"` e `agent.max_steps = 5` (`rag.auto_index = false`).

### Comparativo com Notebooks Mais Atuais

> [!NOTE]
> A linha de base visa `< 2,5 s` de TTFT e `8–15 tok/s` com `LFM3` ~1.7B `Q4_K_M` no `i5-7300U`. As faixas de `tok/s` para notebooks modernos abaixo são **estimativas indicativas** para modelos locais Q4 (~1.7B–3B), variando conforme chassi térmico e largura de banda de memória.

| Classe de Máquina | Hardware Típico | Preset Recomendado | Nível Liquid AI | Ajustes / Comportamento Esperado | `tok/s` Indicativo (Q4 ~1.7B–3B) |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **Referência: `i5-7300U` Hackintosh** | 2C/4T AVX2 (15W), 8 GB RAM, CPU-only | `edge_8gb` (`hackintosh_i5_7300u_8gb`) | **Nível C** (ou **B** sob demanda) | Defaults (`num_thread = 2`, `single_active`, `num_ctx = 4096`, `ram_budget_mb = 2200`). Use `low_power = true` na bateria. | ~8–15 tok/s |
| **Apple Silicon de Entrada (`M1/M2/M3`, 8 GB)** | Memória Unificada 8 GB + GPU Metal | `edge_8gb` | **Nível B** (`single_active`) | Mantenha `single_active` pelos 8 GB compartilhados com macOS/GPU; aceleração Metal entrega alta fluidez sem tuning manual de threads. | ~45–80 tok/s |
| **Ultrabook x86 Atual (`Core Ultra` / `Ryzen 7040/8040`, 16 GB)** | 6–14 núcleos, 16 GB RAM | `balanced_16gb` | **Nível B** ou **Nível A** | Habilita `coexist_embed`, `num_ctx = 8192`, `num_batch = 256`, `keep_alive = "5m"`, `ram_budget_mb = 8192` e `max_steps = 10`. | ~20–40 tok/s (CPU) |
| **Apple Silicon Pro/Max (`M2/M3/M4 Pro`, 16–36 GB)** | Metal GPU de alta banda, 16–36 GB RAM | `balanced_16gb` ou `custom` | **Nível A** | Roda `LFM3` + `LFM2.5-embedding` + `d1` com folga e permite `num_ctx = 8192–16384` ou modelos maiores (`ram_budget_mb = 12288+`). | ~70–130+ tok/s |
| **Notebook com GPU Dedicada (`RTX 4060/4070`, 8 GB VRAM)** | GPU CUDA/Vulkan dedicada, 16–32 GB RAM | `balanced_16gb` ou `custom` | **Nível A** | Offload total em VRAM mantém TTFT `< 300 ms` e viabiliza `max_output_tokens = 1536–2048`. | ~90–150+ tok/s |

---

## Status do Roadmap v2.0

Todas as fases definidas em [docs/PRD.md](../docs/PRD.md) estão concluídas:

| Fase | Escopo Principal | Status |
| :--- | :--- | :---: |
| **Especificação** | PRD completo ([docs/PRD.md](../docs/PRD.md)) + dev-kit multi-agente ([chatollama-v2](../.agents/plugins/chatollama-v2/README.md)) | ✅ Concluído |
| **Fase 0** | Higiene (`Icon\r`), `ci.yml` (`StyLua`, `Selene`, `LuaLS`, `mini.test`) e `release.yml` | ✅ Concluído |
| **Fase 1** | `config.lua` v2, preset `edge_8gb`, `:checkhealth chatollama`, cliente Ollama nativo via `vim.system()` | ✅ Concluído |
| **Fase 2** | 21 templates Markdown + YAML em 3 camadas, migração `actions.json`, copy-on-write e hot-reload `BufWritePost` | ✅ Concluído |
| **Fase 3** | UI nativa zero dependências (sidebar, diff inline + undo, winbar, `vim.ui.select`) e `:ChatOllama` | ✅ Concluído |
| **Fase 4** | Harness & Code Agent (`max_steps = 5`), 6 tools MVP, política 3 níveis e `Context Budget` | ✅ Concluído |
| **Fase 5** | `LFM2.5-embedding` sob demanda, `decision` (`d1`/`LFM2.5-encoder`), shims v1, `doc/chatollama.txt` e release `v2.0.0` | ✅ Concluído |

---

## Orientações de Contribuição

Toda contribuição deve preservar as regras em [docs/PRD.md](../docs/PRD.md) e [AGENTS.md](../.agents/plugins/chatollama-v2/rules/AGENTS.md):

1. **Zero dependências obrigatórias & APIs modernas:** proibido usar `nui.nvim`, `plenary.nvim`, `telescope.nvim`, `vim.loop`, `nvim_buf_set_option` ou `nvim_win_set_option`.
2. **100% Offline-First:** nunca adicionar requisições HTTP externas ao fluxo padrão.
3. **Validação local obrigatória antes de abrir PR:**

```bash
bash tests/check_hygiene.sh
stylua --check lua tests plugin
selene lua tests plugin
lua-language-server --check=lua --checklevel=Warning --configpath="$PWD/.luarc.json"
nvim --headless -u NONE -l tests/validate_prompts.lua
nvim --headless --noplugin -u tests/minimal_init.lua -c "lua MiniTest.run()" -c "qa!"
nvim --headless -u NONE -c "helptags doc" -c "qa!" && rm -f doc/tags
```

4. Use **Conventional Commits** (`feat:`, `fix:`, `docs:`, `refactor!:`, `chore:`), preencha o preset e `:checkhealth chatollama` no [template de PR](../.github/PULL_REQUEST_TEMPLATE.md) e não deixe `.DS_Store` nem `Icon\r`.

---

## Créditos e Agradecimentos

Este projeto nasceu como um fork direto do incrível [ChatGPT.nvim](https://github.com/jackMort/ChatGPT.nvim), criado por [jackMort](https://github.com/jackMort).

A fundação de UI e workflows inspirou o **ChatOllama.nvim**, hoje reconstruído para operar 100% localmente com [Ollama](https://ollama.com/) e [Liquid AI](https://www.liquid.ai/). Considere dar uma estrela (⭐) no [repositório original](https://github.com/jackMort/ChatGPT.nvim)!

# PRD — `ChatOllama.nvim` v2.0: Edge-First Harness, Code Agent & UI Nativa

| Campo | Valor |
| :--- | :--- |
| **Produto** | `ChatOllama.nvim` (`v2.0.0` — Refatoração Arquitetural) |
| **Status** | Draft para Aprovação |
| **Data** | 2026-12-08 |
| **Versão Alvo** | `v2.0.0` (Neovim `>= 0.10`) |
| **Hardware de Referência** | Hackintosh macOS Sequoia · Intel Core `i5-7300U` (2C/4T, Kaby Lake-U, 15W TDP, AVX2, Intel HD 620) · 8 GB RAM |
| **Ecossistema de Modelos** | Liquid AI Edge Suite (`LFM3`, `d1`, `LFM2.5-encoder`, `LFM2.5-embedding`) |

---

## 1. Sumário Executivo, Contexto & Objetivos (KPIs)

### 1.1 Visão do Produto
O `ChatOllama.nvim` nasceu como um fork direto do `ChatGPT.nvim` adaptado para apontar para um servidor Ollama local. Embora funcional para Q&A básico, sua arquitetura herda padrões desenhados para APIs pagas em nuvem (OpenAI), alto acoplamento a plugins externos de UI, dependência de rede em tempo de execução para buscar prompts e ausência completa de gestão de recursos locais.

A versão **v2.0** transforma o `ChatOllama.nvim` em um **harness modular e Code Agent de baixo footprint para Neovim (`>= 0.10`)**, 100% offline-first, com interface nativa sem dependências obrigatórias, templates de prompts embutidos e editáveis diretamente no editor, suporte nativo à API do Ollama e orquestração otimizada para os modelos edge da **Liquid AI** (`LFM3`, `d1`, `LFM2.5-encoder`, `LFM2.5-embedding`).

O sistema é calibrado desde a concepção para operar com fluidez em **dispositivos de entrada**, tomando como alvo de referência um **Hackintosh rodando macOS Sequoia em Intel Core i5-7300U (2 núcleos físicos / 4 threads HT, 15W TDP, CPU-only AVX2) com 8 GB de RAM**.

### 1.2 Objetivos e KPIs Mensuráveis

| Dimensão | Métrica / KPI | Meta v2.0 |
| :--- | :--- | :--- |
| **Dependências Obrigatórias** | Plugins externos exigidos no `lazy.nvim` | **0** (`nui.nvim`, `plenary.nvim` e `telescope.nvim` removidos do núcleo) |
| **Startup Time** | Tempo de `require("chatollama").setup()` (lazy-load) | **`< 15 ms`** |
| **Footprint Lua** | Memória adicional do processo Neovim com plugin ativo | **`< 15 MB`** |
| **Orçamento de RAM (Preset Alvo)** | Pico de RAM do processo de inferência no `edge_8gb` | **`<= 2.2 GB`** (teto rígido de `2.5 GB` para evitar swap no macOS Sequoia 8 GB) |
| **Responsividade no `i5-7300U`** | TTFT em prompt curto (`<= 1.000` tokens) com `LFM3` ~1.7B `Q4_K_M` | **`< 2.5 s`** e throughput alvo de **`8–15 tok/s`** sem travar a UI do macOS/Neovim |
| **Privacidade & Offline** | Chamadas de rede externas obrigatórias em runtime | **0** (100% local; zero `curl` para GitHub/CDNs) |
| **Qualidade & CI/CD** | Validação automática em Pull Requests | **100%** dos PRs testados em `ubuntu-latest` e `macos-latest` × Neovim `stable` e `nightly` |

---

## 2. Diagnóstico da Base Atual (v1) vs. Arquitetura Alvo (v2)

### 2.1 Diagnóstico Técnico do Código Atual

Uma auditoria direta do repositório identificou os seguintes débitos estruturais que motivam a refatoração v2.0:

| Arquivo / Componente Atual | Estado Observado (v1) | Impacto / Problema |
| :--- | :--- | :--- |
| `lua/chatollama/flows/chat/base.lua` | Monolito de **~1.780 linhas** fortemente acoplado a `nui.layout` e `nui.popup`, misturando estado de sessão, rendering, keymaps e streaming | Alto custo de manutenção, footprint excessivo e impossibilidade de evoluir para fluxos agênticos limpos |
| `lua/chatollama/code_edits.lua` | **405 linhas** acopladas a `nui.layout` e APIs depreciadas do Neovim (`nvim_buf_set_option`, `nvim_win_set_option`) | Layout rígido e avisos de depreciação no Neovim 0.10+ |
| `lua/chatollama/api.lua` | Hardcoded em `localhost:11434/v1/*`, chaves `openai_params` / `openai_edit_params`, dummy `Authorization`, `plenary.job` e `vim.loop.spawn` | Ignora a API nativa do Ollama (`/api/chat`, `/api/embed`, `/api/ps`, `keep_alive`, `num_ctx`, `num_thread`, telemetria local) e impede plugabilidade de `d1`/`encoder` |
| `lua/chatollama/prompts.lua` | Executa `curl` em runtime para `awesome-chatgpt-prompts` no GitHub, acoplado a `telescope.nvim` | Quebra a garantia **100% offline**, mistura personas genéricas legadas e não permite edição local |
| `lua/chatollama/flows/actions/actions.json` | 15 ações estáticas em JSON separadas do sistema de prompts | Sem editor dedicado no Neovim, sem escopo por projeto e desconectado de ferramentas agênticas |
| `lua/chatollama/flows/chat/tokens.lua` | Calcula custos em dólar americano usando tabela `davinci = 0.000002` | Telemetria irrelevante para modelos locais gratuitos em hardware restrito |
| `lua/chatollama/context/` | Módulos `init.lua`, `lsp.lua` e `project.lua` com suporte inicial a `@` refs e `.ChatOllama.md` | Boa base conceitual, mas sem orçamento de tokens (`context budget`) nem busca semântica sob demanda |
| `.github/workflows/default.yml` & repo | CI único rodando apenas `stylua-action@v2` em `actions/checkout@v3`; `lua/tests/` (`utils_spec.lua`, `project_spec.lua`) não roda no CI; presença de arquivos `Icon\r` do macOS; `docs/` ignorado | Ausência de testes automatizados, sem linting estático, sem automação de release/vimdoc |

### 2.2 Arquitetura Alvo (v2.0)

```mermaid
flowchart TD
    User["Usuário Neovim (>= 0.10)"] --> Cmd["Comando Unificado :ChatOllama & Keymaps"]
    Cmd --> UI["UI Nativa (Sidebar Markdown / Diff Inline / Winbar / vim.ui.select)"]
    Cmd --> Prompts["Gerenciador de Prompts (Markdown + YAML Frontmatter · 3 Camadas)"]
    Cmd --> Harness["Harness / Code Agent Loop (Budget + Security Gate)"]

    Harness --> Tools["6 Tools MVP (read_file, search_grep, list_files, edit_buffer_diff, diagnostics_lsp, run_shell)"]
    Harness --> Context["Context Engine (@file, @buffer, @lsp, @diagnostics, @project, @search)"]
    Harness --> Router["Role Orchestrator & Presets (edge_8gb / hackintosh_i5_7300u_8gb)"]

    Router --> Providers["Camada de Provedores (vim.system)"]
    Providers --> Ollama["Ollama Native API (/api/chat, /api/embed, /api/ps, /api/tags)"]
    Providers --> Compat["Adaptador llama.cpp / OpenAI-Compatible"]
    Providers --> Decision["Adaptador Decision / Encoder (d1, LFM2.5-encoder)"]

    Prompts --> Harness
    Tools --> UI
```

### 2.3 Estrutura de Diretórios Proposta (v2.0)

```text
.
├── .github/
│   ├── dependabot.yml
│   └── workflows/
│       ├── ci.yml                 # StyLua, Selene/LuaLS, hygiene, mini.test (Linux + macOS)
│       └── release.yml            # Release Please + panvimdoc (doc/chatollama.txt)
├── docs/
│   └── PRD.md
├── lua/
│   └── chatollama/
│       ├── init.lua               # Entrypoint público & shims de depreciação
│       ├── config.lua             # Schema v2.0 + merge com preset ativo
│       ├── commands.lua           # Subcomando :ChatOllama <subcmd> + completions
│       ├── health.lua             # :checkhealth chatollama (CPU, RAM, Ollama, modelos)
│       ├── presets/
│       │   ├── init.lua           # Resolução de presets & políticas de memória
│       │   ├── edge_8gb.lua       # Preset alvo (alias hackintosh_i5_7300u_8gb)
│       │   └── balanced_16gb.lua
│       ├── providers/
│       │   ├── init.lua           # Contrato unificado de provedores & ciclo de vida
│       │   ├── ollama.lua         # API nativa via vim.system() + NDJSON streaming
│       │   ├── openai_compat.lua  # Fallback llama.cpp server / /v1/*
│       │   └── decision.lua       # Adaptador d1 / LFM2.5-encoder (roteamento/classificação)
│       ├── agent/
│       │   ├── loop.lua           # Loop agêntico enxuto, max_steps, detecção de loop
│       │   ├── policy.lua         # Política de segurança em 3 níveis + allow/denylist
│       │   └── tools/             # 1 arquivo por tool MVP
│       ├── context/
│       │   ├── init.lua           # Orquestrador de @refs & token budget
│       │   ├── budget.lua         # Alocação dinâmica dentro de num_ctx
│       │   ├── lsp.lua            # Símbolos e diagnósticos LSP
│       │   ├── project.lua        # .ChatOllama.md, AGENTS.md, manifestos
│       │   └── rag.lua            # Índice vetorial leve sob demanda (LFM2.5-embedding)
│       ├── prompts/
│       │   ├── store.lua          # Loader 3 camadas + copy-on-write + hot-reload
│       │   ├── frontmatter.lua    # Parser YAML frontmatter em Lua puro
│       │   └── editor.lua         # Fluxo CRUD dentro do Neovim
│       └── ui/
│           ├── sidebar.lua        # Split docked / float em Markdown editável
│           ├── diff.lua           # Preview e aprovação de patches com extmarks
│           ├── winbar.lua         # Telemetria local (tok/s, ctx, modelo, RAM)
│           └── picker.lua         # vim.ui.select + adapters opcionais
├── prompts/                       # Templates embutidos (100% offline)
│   ├── coding/
│   ├── agent/
│   ├── diagnostics/
│   └── writing/
├── plugin/
│   └── chatollama.lua             # Registro mínimo de comandos (lazy-friendly)
└── tests/                         # Suíte headless mini.test
```

---

## 3. Estratégia de Modelos Edge da Liquid AI & Orquestração Multi-Papel

### 3.1 Fundamento Arquitetural (Liquid Foundation Models)
Os modelos **Liquid AI** empregam arquiteturas híbridas não puramente baseadas em atenção quadrática (combinando convoluções curtas com *gated convolutions*, *sliding-window attention* e camadas pontuais de atenção global). Na prática, isso resulta em **KV cache substancialmente menor** e maior eficiência aritmética por token em **CPUs x86_64 com AVX2 e RAM restrita** quando comparados a Transformers densos equivalentes.

### 3.2 Papéis Especializados no Harness

| Papel no Plugin (`role`) | Modelo Liquid AI Alvo | Função no Workflow | Pegada Estimada (`edge_8gb`) |
| :--- | :--- | :--- | :--- |
| **`chat` / `agent` / `edit`** | **`LFM3`** (ex.: classe `LFM3-1.7B` em `Q4_K_M` ou `Q4_0`) | Geração de código, edição via diff, raciocínio de tool calls e respostas no chat | ~1.0–1.3 GB RAM (inclui KV cache em `num_ctx = 4096`) |
| **`embed`** | **`LFM2.5-embedding`** (`350M`) | Bi-encoder denso multilíngue (contexto longo) para indexação vetorial local e busca semântica (`@search`) sob demanda | ~250–350 MB RAM (carregado sob demanda e descarregado após uso) |
| **`router` / `decision`** | **`d1`** (ex.: `d1-omni-600M` / `d1-2B`) e/ou **`LFM2.5-encoder`** (`230M` / `350M`) | Decisão *zero output tokens* (single forward pass, 200–300 ms): roteamento de intenção (`chat` vs. `agent` vs. `edit`), pré-seleção de tools, classificação de risco e triagem de chunks relevantes | ~250–500 MB (ou ~1.2 GB se `d1-2B`, respeitando `single_active`) |

### 3.3 Matriz de Degradação e Fallback Gracioso

Nem todo ambiente local terá os três tipos de modelo instalados ou servidos simultaneamente. O orquestrador de papéis deve operar em três níveis automáticos sem interromper o usuário:

| Nível | Modelos Disponíveis | Comportamento do Harness |
| :--- | :--- | :--- |
| **Nível A (Pipeline Completo)** | `LFM3` + `LFM2.5-embedding` + (`d1` ou `LFM2.5-encoder`) | `router` classifica intenção e filtra o subconjunto mínimo de tools/chunks (economizando contexto do `LFM3`); `embed` indexa sob demanda; `LFM3` executa geração/edição |
| **Nível B (Sem Decision/Encoder)** | `LFM3` + `LFM2.5-embedding` | Roteamento feito por heurística determinística em Lua (comandos, `@` refs e regras de frontmatter); `@search` usa `LFM2.5-embedding` via `/api/embed` |
| **Nível C (Somente Gerador — Mínimo)** | Apenas `LFM3` (ou qualquer modelo Ollama configurado) | Busca textual via `rg`/`search_grep` + LSP + seleção visual; todo o orçamento de RAM é reservado para `LFM3` sem trocas de modelo |

---

## 4. Camada de Provedores e Inferência Local

### 4.1 Migração para API Nativa do Ollama (Backend Primário)
Toda a execução de subprocessos HTTP migra de `plenary.job` + `vim.loop.spawn` para **`vim.system()`** nativo do Neovim 0.10+, com streaming assíncrono em **NDJSON** (uma linha JSON por chunk) e cancelamento limpo via `proc:kill("sigterm")`.

Endpoints obrigatórios no adaptador `providers/ollama.lua`:

| Endpoint | Uso no `ChatOllama.nvim` | Benefício Direto no Hardware Alvo |
| :--- | :--- | :--- |
| `POST /api/chat` | Chat, Edit e Code Agent com `tools`, `stream = true`, `keep_alive` e `options` (`num_ctx`, `num_thread`, `num_batch`, `temperature`, `top_p`) | Permite injetar `num_thread = 2` e `num_ctx = 4096` por requisição e capturar métricas reais (`eval_count`, `eval_duration`, `prompt_eval_count`, `prompt_eval_duration`) |
| `POST /api/embed` | Vetorização em lote de chunks para `LFM2.5-embedding` | Suporte nativo a embeddings sem adaptadores externos |
| `GET /api/tags` | Listagem de modelos locais disponíveis para seleção e validação do preset | Picker de modelos offline instantâneo |
| `GET /api/ps` | Leitura dos modelos atualmente residentes em RAM e expiração | Detecção de pressão de memória antes de carregar novo modelo |
| `POST /api/show` | Inspeciona família, quantização e `context_length` do modelo selecionado | Ajusta dinamicamente o teto do `Context Budget` |
| `POST /api/chat` (`keep_alive = 0`) | Descarregamento imediato do modelo ativo | Viabiliza a política `single_active` em 8 GB RAM |

### 4.2 Camada de Adaptadores Plugável
Para permitir a execução de variantes de `d1`, `LFM2.5-encoder` ou builds GGUF experimentais antes da padronização completa no Ollama, todos os provedores implementam um contrato Lua comum (`chat_stream`, `embed`, `decide`, `list_models`, `unload`, `health`):

1. **`ollama` (padrão):** API nativa em `http://127.0.0.1:11434`.
2. **`llamacpp` / `openai_compat`:** compatível com `llama-server` ou servidores OpenAI-compatible locais (útil para flags experimentais de CPU/AVX2).
3. **`decision`:** adaptador dedicado para modelos de decisão/encoder (`d1` / `LFM2.5-encoder`), enviando `{ input, choices / labels / schema }` para um endpoint local (ex.: sidecar Python/ONNX ou `llama.cpp` server) ou API Liquid configurada explicitamente pelo usuário (desabilitada por padrão para manter o comportamento 100% offline).

---

## 5. Sistema de Presets & Especificação do Preset Alvo (`edge_8gb` / `hackintosh_i5_7300u_8gb`)

### 5.1 Anatomia do Sistema Alvo
O preset de referência foi projetado especificamente para as restrições reais do hardware informado:

- **Processador:** Intel Core **`i5-7300U`** (arquitetura Kaby Lake-U, **2 núcleos físicos / 4 threads com Hyper-Threading**, clock base 2.6 GHz / boost 3.5 GHz, 3 MB L3 cache, instruções **AVX2/FMA**, **TDP de 15W**).
- **Gráficos / Aceleração:** Intel HD Graphics 620 (iGPU compartilhando a mesma RAM principal; sem suporte a Apple Silicon MLX ou CUDA) → inferência **100% CPU-only via AVX2**.
- **Memória & Sistema Operacional:** **8 GB de RAM** compartilhados sob **macOS Sequoia**. Em repouso com editor + terminal + serviços de sistema, o macOS Sequoia consome tipicamente **3.5–4.5 GB de RAM**, deixando **~3.5–4.0 GB disponíveis** antes de acionar compressão agressiva de memória e swap em SSD.

### 5.2 Parâmetros Técnicos do Preset `edge_8gb` (Alias: `hackintosh_i5_7300u_8gb`)

| Parâmetro | Valor no `edge_8gb` | Justificativa Técnica para `i5-7300U` + macOS Sequoia 8 GB |
| :--- | :--- | :--- |
| `num_thread` | **`2`** | **Igual ao número exato de núcleos físicos (2C).** Usar 3 ou 4 threads ativa Hyper-Threading em carga AVX2 pesada, gerando contenção de unidades de execução e cache L3, aquecimento rápido no envelope de **15W TDP** (*thermal throttling*) e travamentos na UI do macOS/Neovim. Com 2 threads, o throughput é maximizado e 2 threads lógicas ficam livres para SO + LSP + Neovim. |
| `num_batch` | **`64`** | Reduz picos de latência no *prompt eval* e evita saturação térmica contínua em notebooks ultrafinos de 15W. |
| `num_ctx` | **`4096`** | Equilibra capacidade suficiente para harness com 1–2 arquivos + diff e KV cache enxuto em modelos híbridos `LFM3`. Modo opcional `low_power` reduz para `2048`. |
| `max_output_tokens` | **`768`** | Mantém respostas objetivas e evita gerações longas de dezenas de segundos em CPU. |
| `memory_policy` | **`"single_active"`** | Garante no máximo **1 modelo residente na RAM** por vez. Ao alternar entre `embed`, `router` e `chat`, envia `keep_alive = 0` para o modelo anterior (e valida via `/api/ps`) antes de carregar o próximo. |
| `ram_budget_mb` | **`2200`** | Teto preventivo de RAM para modelos; bloqueia ou alerta antes de carregar modelos > 2.2 GB (ex.: modelos 7B/8B) que causariam *swap thrashing*. |
| `keep_alive` | **`"45s"`** | Libera RAM rapidamente após o término da interação, devolvendo memória ao macOS/LSP. |
| `agent.max_steps` | **`5`** | Limita turnos autônomos para controlar tempo de parede e energia em CPU. |
| `agent.rag.auto_index` | **`false`** (sob demanda) | Indexa apenas quando solicitado (`@search`) e apenas arquivos abertos/relevantes, evitando CPU em background. |

### 5.3 Comparativo de Presets Embutidos

| Característica | `edge_8gb` (alias `hackintosh_i5_7300u_8gb`) | `balanced_16gb` | `custom` |
| :--- | :--- | :--- | :--- |
| **Perfil Alvo** | `i5-7300U` (2C/4T, 15W), 8 GB RAM, macOS Sequoia | 4–8 núcleos físicos, 16 GB+ RAM | Definido integralmente pelo usuário |
| **`memory_policy`** | `"single_active"` (unload explícito via `keep_alive = 0`) | `"coexist_embed"` (mantém `embed` + `chat` residentes) | Configurável |
| **`num_thread`** | `2` | `math.max(2, physical_cores - 1)` | Manual |
| **`num_ctx` / `num_batch`** | `4096` / `64` | `8192` / `256` | Manual |
| **`keep_alive`** | `"45s"` | `"5m"` | Manual |
| **`ram_budget_mb`** | `2200` | `8192` | Opcional |

### 5.4 Diagnóstico Integrado (`:checkhealth chatollama`)
O comando nativo `:checkhealth chatollama` deve inspecionar e reportar:
1. **Versão do Neovim** (exigir `>= 0.10.0`) e presença opcional de `rg` / `git`.
2. **Hardware & SO** (via `sysctl hw.physicalcpu hw.logicalcpu hw.memsize` e `vm_stat` no macOS; `/proc/cpuinfo` e `/proc/meminfo` no Linux): exibir núcleos físicos vs. lógicos, RAM total/livre atual e swap em uso.
3. **Conectividade Ollama** (`/api/tags` e `/api/ps`): status do daemon, modelos atualmente carregados e memória consumida.
4. **Aderência ao Preset `edge_8gb`:** alertar se `OLLAMA_KV_CACHE_TYPE=q8_0`, `OLLAMA_FLASH_ATTENTION=1`, `OLLAMA_MAX_LOADED_MODELS=1` e `OLLAMA_NUM_PARALLEL=1` não estiverem configuradas no ambiente do Ollama, e avisar caso o modelo configurado ultrapasse `ram_budget_mb`.

---

## 6. Harness & Code Agent de Baixo Footprint

### 6.1 Fluxo de Execução Agêntico

```mermaid
flowchart LR
    Input["Prompt do Usuário + @Contexto"] --> Route["Router (d1/Encoder ou Heurística Lua)"]
    Route --> Budget["Context Budget (<= num_ctx)"]
    Budget --> EnsureModel["Memory Policy (single_active -> unload anterior)"]
    EnsureModel --> LLM["Inferência LFM3 (/api/chat)"]
    LLM --> CheckTool{"Tool Call?"}
    CheckTool -- "Não" --> Final["Resposta Streaming na Sidebar"]
    CheckTool -- "Sim" --> Gate{"Security Gate (Nível 1/2/3)"}
    Gate -- "Nível 1 (Read)" --> Exec["Executa Tool"]
    Gate -- "Nível 2 (Diff) / Nível 3 (Shell)" --> Approve{"Aprovação do Usuário"}
    Approve -- "Aprovado" --> Exec
    Approve -- "Rejeitado / Editado" --> Observe["Feedback ao Modelo"]
    Exec --> Observe
    Observe --> StepCheck{"step < max_steps?"}
    StepCheck -- "Sim" --> Budget
    StepCheck -- "Não" --> Final
```

### 6.2 Especificação das 6 Tools do MVP

Todas as ferramentas possuem **limites rígidos de saída** no preset `edge_8gb` para proteger o orçamento de `4096` tokens e evitar poluição de contexto:

| Tool | Nível de Segurança | Parâmetros Principais | Limites Padrão (`edge_8gb`) & Comportamento |
| :--- | :--- | :--- | :--- |
| **`read_file`** | Nível 1 (Auto) | `path`, `start_line`, `end_line` | Restrito ao `workspace_root` (bloqueia *path traversal*); teto de **150 linhas** ou **6 KB** por chamada, retornando metadado de truncamento caso o arquivo seja maior |
| **`search_grep`** | Nível 1 (Auto) | `pattern`, `glob`, `path` | Usa `rg --vimgrep` (fallback `grep -rn`) respeitando `.gitignore`; teto de **30 ocorrências** |
| **`list_files`** | Nível 1 (Auto) | `path`, `depth` | Lista árvore ignorando `.git`/`node_modules`; `depth <= 3`, teto de **80 entradas** |
| **`diagnostics_lsp`** | Nível 1 (Auto) | `path`, `severity` | Lê `vim.diagnostic.get()` diretamente do Neovim (zero custo de processo externo); teto de **25 diagnósticos** |
| **`edit_buffer_diff`** | **Nível 2 (Preview + Aprovação)** | `path`, `hunks` (search/replace exato com contexto) | Nunca sobrescreve silenciosamente: abre preview de diff interativo; aplica via `nvim_buf_set_lines` preservando a **árvore de undo nativa (`u`)** |
| **`run_shell`** | **Nível 3 (Confirmação Explícita)** | `command`, `cwd` | Executa via `vim.system()` com `timeout_ms = 15000`; trunca `stdout`/`stderr` a **4 KB** (priorizando cauda + cabeça do erro) |

### 6.3 Política de Segurança em 3 Níveis
- **Nível 1 — Leitura (`read_only`):** execução automática dentro do diretório raiz do projeto.
- **Nível 2 — Mutação de Código (`buffer_write`):** exige visualização do diff proposto e confirmação explícita do usuário (`a` aceitar hunk/arquivo, `r` rejeitar, `e` ajustar).
- **Nível 3 — Execução de Sistema (`shell_exec`):** exibe diálogo modal destacando exatamente o comando e o `cwd`. Possui:
  - **`denylist` padrão intransponível no modo agente:** bloqueia padrões destrutivos (`rm -rf /`, `sudo`, `mkfs`, `dd if=`, `curl ... | sh`, `:(){:|:&};:`).
  - **`allowlist` opcional configurável:** usuário pode optar por auto-aprovar apenas comandos read-only explícitos (ex.: `git status`, `git diff`, `stylua --check`).

### 6.4 Motor de Contexto com Orçamento (`Context Budget`)
Substitui a concatenação irrestrita de `@refs` em `context/init.lua` por alocação proporcional ao `num_ctx` do preset:
- **Referências suportadas:** `@file:<caminho>`, `@buffer`, `@selection`, `@lsp` (definição/assinatura), `@diagnostics`, `@project` (`.ChatOllama.md`, `AGENTS.md`, manifestos) e `@search:<query>` (RAG sob demanda via `LFM2.5-embedding` ou `rg`).
- **Orçamento padrão (`num_ctx = 4096`):**
  - System prompt + definição compacta de tools: **~20%** (`~820` tokens)
  - Contexto explícito (`@` refs) + resultados de tools: **~40%** (`~1.640` tokens, com truncamento inteligente preservando linhas relevantes)
  - Histórico recente da conversa (*sliding window* com resumo/descarte dos turnos mais antigos): **~20%** (`~820` tokens)
  - Reserva garantida de geração (`max_output_tokens`): **~20%** (`~768` tokens)

---

## 7. Redesenho da Interface (UI/UX) Nativa — Zero Dependências (Neovim 0.10+)

### 7.1 Princípios de Design
- **Remoção total de `nui.nvim`, `plenary.nvim` e `telescope.nvim`** como dependências obrigatórias.
- **API 100% moderna:** apenas `vim.api.nvim_open_win`, `vim.api.nvim_buf_set_extmark`, `vim.diagnostic`, `vim.ui.select`, `vim.ui.input` e `vim.system` (zero `nvim_buf_set_option` ou `vim.loop`).

### 7.2 Componentes da Nova Interface

1. **Sidebar de Chat & Agent (`ui/sidebar.lua`)**
   - Abre por padrão como **split vertical à direita** (`width = 42%` ou configurável), com atalho (`gl`) para alternar para **janela flutuante centralizada** (`80% × 80%`).
   - Buffer principal em `filetype = "markdown"` aproveitando Treesitter/conceal nativo do Neovim para blocos de código, headers e listas.
   - Blocos de `Tool Call` e `Tool Output` renderizados em seções colapsáveis (folds automáticos fechados por padrão para manter a leitura limpa).
   - Caixa de input integrada na base do painel (multilinha, redimensionamento automático de altura, histórico com `<C-p>`/`<C-n>`, autocomplete de `@refs` e `/comandos`).

2. **Modo de Edição & Diff Inline (`ui/diff.lua`)**
   - Substitui as 4 janelas simultâneas do antigo `code_edits.lua` por preview inline/split limpo sobre o próprio buffer (ou split temporário comparativo) usando **extmarks** (`ChatOllamaDiffAdd`, `ChatOllamaDiffDel`).
   - Atalhos diretos e consistentes: `a` (aceitar hunk/tudo), `r` (rejeitar), `d` (alternar visualização inline/unified), `e` (refinar instrução), `]h`/`[h` (navegar hunks).

3. **Winbar de Telemetria Local (`ui/winbar.lua`)**
   - Substitui `tokens.lua` (que estimava dólares do `davinci`) por indicadores úteis para inferência edge:
     - `[edge_8gb] · lfm3:1.7b · ctx 1.4k/4.0k · 11.4 tok/s · RAM ~1.3 GB`
   - Sinalização visual clara durante troca de modelo (`[unloading embed -> loading lfm3]`) ou aguardo de aprovação de tool.

4. **Pickers Desacoplados (`ui/picker.lua`)**
   - Utiliza `vim.ui.select` / `vim.ui.input` nativos por padrão (compatível instantaneamente com `dressing.nvim`, `snacks.picker`, `fzf-lua` ou `telescope.nvim` se o usuário já os utilizar).
   - Inclui adaptador opcional para preview rico quando `snacks.picker`, `fzf-lua` ou `telescope.nvim` estiverem detectados via `pcall(require, ...)`.

---

## 8. Sistema de Templates de Prompts Embutidos e Editáveis no Neovim

### 8.1 Eliminação da Dependência Remota e Unificação
O arquivo `prompts.lua` (que baixava CSV remoto via `curl`) e o `actions.json` (estático e isolado) são substituídos por um **catálogo unificado de templates em Markdown com frontmatter YAML** embutido diretamente no repositório (`prompts/`).

### 8.2 Especificação do Formato (Markdown + YAML Frontmatter)
Um parser leve em Lua puro (`prompts/frontmatter.lua`, ~120 linhas, sem dependências C/LuaRocks) lê metadados estruturados e o corpo do prompt com placeholders (`{{input}}`, `{{filetype}}`, `{{diagnostic}}`, `{{selection}}`, `{{file}}`, `{{lang}}`):

```markdown
---
id: fix_bugs
title: Corrigir Bugs
category: coding
mode: edit
strategy: diff_inline
model_role: edit
tools: []
description: Identifica e corrige bugs preservando estilo e assinatura.
variables:
  - name: filetype
    source: buffer_filetype
  - name: input
    source: selection_or_buffer
params:
  temperature: 0.1
---
Analise o código {{filetype}} abaixo, identifique falhas lógicas ou edge cases e retorne apenas o código corrigido, mantendo a indentação original e sem envolver em blocos markdown.

{{input}}
```

### 8.3 Hierarquia de Resolução em 3 Camadas
Os templates são resolvidos por `id` na seguinte ordem de precedência (do menor para o maior):
1. **`builtin` (somente leitura):** `<plugin_root>/prompts/<categoria>/<id>.md`
2. **`user` (global editável):** `vim.fn.stdpath("config") .. "/chatollama/prompts/<categoria>/<id>.md"`
3. **`project` (por repositório, opt-in):** `<workspace_root>/.chatollama/prompts/<categoria>/<id>.md`

### 8.4 Catálogo Embutido Inicial (100% Offline)
- **Migrados e refinados de `actions.json`:** `fix_bugs`, `explain_code`, `add_tests`, `docstring`, `optimize_code`, `fix_diagnostic`, `fix_diagnostics`, `explain_diagnostic`, `code_readability_analysis`, `summarize`, `translate`, `grammar_correction`, `complete_code`.
- **Novos templates modernos (Code Agent & Edge):** `agent_coder` (implementação guiada por testes), `agent_debugger` (investigação com LSP + grep + shell), `refactor_minimal` (mudanças cirúrgicas para modelos ~2B), `pr_reviewer` (revisão de `git diff`), `commit_message` (Conventional Commits) e `architecture_reviewer`.

### 8.5 Fluxo CRUD Dentro do Neovim + Hot-Reload
| Comando | Comportamento no Editor |
| :--- | :--- |
| `:ChatOllama prompt list` | Abre picker com filtro por categoria/modo e indicação da camada ativa (`[builtin]`, `[user]`, `[project]`) |
| `:ChatOllama prompt new [id]` | Solicita `id` e `categoria`, cria arquivo com *skeleton* YAML válido em `stdpath("config")/chatollama/prompts/` e abre em buffer para edição |
| `:ChatOllama prompt edit [id]` | Se o template for `builtin`, executa **copy-on-write** automático para a camada `user` preservando o original do plugin e abre o buffer no Neovim |
| `:ChatOllama prompt clone <src> <dst>` | Duplica qualquer template existente para criar variações personalizadas |
| `:ChatOllama prompt reset [id]` | Remove o override da camada `user` (após confirmação) e restaura o `builtin` |
| `:ChatOllama prompt delete [id]` | Remove um template criado pelo usuário (não apaga `builtin`) |
| **Auto-validação & Hot-Reload** | Autocomando `BufWritePost` nos diretórios de prompts valida o frontmatter YAML (reportando erros via `vim.diagnostic` no próprio buffer) e recarrega o registro em memória instantaneamente sem reiniciar o Neovim |

---

## 9. Comandos, Schema de Configuração v2.0 e Compatibilidade Retroativa

### 9.1 Comando Unificado `:ChatOllama`
Todos os fluxos passam a convergir em um único comando raiz com autocompletar contextual (`complete`):

| Subcomando | Descrição |
| :--- | :--- |
| `:ChatOllama chat` (ou `:ChatOllama`) | Abre/alterna a sidebar de chat |
| `:ChatOllama agent [prompt]` | Inicia sessão no modo Code Agent com tools habilitadas |
| `:ChatOllama edit [instrução]` | Dispara edição inline com preview de diff na seleção/buffer |
| `:ChatOllama run <template_id> [args]` | Executa um template embutido/customizado (substitui `ChatOllamaRun`) |
| `:ChatOllama prompt <list\|new\|edit\|clone\|reset\|delete>` | Gerencia e edita templates de prompts dentro do Neovim |
| `:ChatOllama preset [nome]` | Exibe ou alterna o preset ativo em runtime (`edge_8gb`, `balanced_16gb`, `custom`) |
| `:ChatOllama models` | Lista/seleciona modelos via Ollama `/api/tags` e mostra residentes via `/api/ps` |
| `:ChatOllama status` | Exibe telemetria de RAM, modelo ativo, contexto e última velocidade (`tok/s`) |
| `:ChatOllama stop` | Interrompe geração em curso e/ou descarrega modelo ativo (`keep_alive = 0`) |

### 9.2 Schema de Configuração `setup()` (v2.0)

```lua
require("chatollama").setup({
  preset = "edge_8gb", -- alias aceito: "hackintosh_i5_7300u_8gb" | "balanced_16gb" | "custom"

  providers = {
    default = "ollama",
    ollama = {
      base_url = "http://127.0.0.1:11434",
      timeout_ms = 60000,
    },
    decision = {
      enabled = false, -- habilitar ao configurar endpoint d1 / LFM2.5-encoder local
      provider = "decision",
      base_url = "http://127.0.0.1:11435",
    },
  },

  models = {
    chat = { model = "lfm3:1.7b-q4_K_M" },
    edit = { model = "lfm3:1.7b-q4_K_M", temperature = 0.1 },
    agent = { model = "lfm3:1.7b-q4_K_M", temperature = 0.15 },
    embed = { model = "lfm2.5-embedding:350m", enabled = false },
    router = { model = "d1-omni:600m", enabled = false },
  },

  agent = {
    max_steps = 5,
    shell_policy = {
      confirm = true,
      allowlist = { "git status", "git diff" },
      denylist = { "rm -rf", "sudo", "mkfs", "dd if=" },
    },
  },

  prompts = {
    enable_project_dir = false, -- opt-in para .chatollama/prompts/
  },

  ui = {
    layout = "sidebar", -- "sidebar" | "float"
    width = 0.42,
    show_winbar = true,
    picker = "auto",    -- "auto" (snacks/fzf-lua/telescope se instalado, senão vim.ui.select)
  },
})
```

### 9.3 Estratégia de Migração e Shims Temporários
Para suavizar a transição da v1 para a v2.0, shims de compatibilidade emitirão `vim.deprecate()` durante **1 ciclo minor (`v2.0` → remoção em `v2.1`)**:

| Legado (v1) | Novo Equivalente (v2.0) | Comportamento do Shim |
| :--- | :--- | :--- |
| `openai_params` | `models.chat` + `preset` | Mapeia `model`, `temperature`, `top_p`, `max_tokens` para `models.chat` com aviso |
| `openai_edit_params` | `models.edit` | Mapeia para `models.edit` com aviso |
| `:ChatOllamaActAs` | `:ChatOllama prompt list` | Abre o novo picker de prompts filtrando personas/templates |
| `:ChatOllamaRun <ação>` | `:ChatOllama run <id>` | Encaminha execução para o novo runner de templates |
| `:ChatOllamaEditWithInstructions` | `:ChatOllama edit` | Encaminha para o novo fluxo de diff inline |
| `:ChatOllamaCompleteCode` | `:ChatOllama run complete_code` | Executa template `complete_code` |

---

## 10. Pipeline de CI/CD & Governança do Repositório (GitHub Actions)

O pipeline atual (`.github/workflows/default.yml`, que executa apenas `stylua-action@v2` em `checkout@v3`) será substituído por uma esteira completa dividida em **CI (qualidade contínua)** e **CD (entrega e documentação)**.

### 10.1 Workflow de CI (`.github/workflows/ci.yml`)
Disparado em `push` para `main` e em todo `pull_request`:

1. **Job `lint-and-format` (`ubuntu-latest`):**
   - `actions/checkout@v4`
   - **StyLua:** `stylua --check lua tests plugin` respeitando `.stylua.toml`.
   - **Selene:** análise estática Lua com `selene.toml` configurado para biblioteca padrão do Neovim (`vim` global, detecção de variáveis não usadas, shadowing e APIs inválidas).
   - **LuaLS Check:** checagem de anotações LuaCATS com `lua-language-server --check`.
2. **Job `repo-hygiene` (`ubuntu-latest`):**
   - Falha se existirem arquivos residuais de Finder/macOS (`Icon\r`, `.DS_Store`).
   - Falha se detectar URLs HTTP/HTTPS externas hardcoded dentro de `lua/` (garantindo o princípio offline-first).
   - Script Lua headless que carrega todos os templates de `prompts/**/*.md`, valida frontmatter YAML obrigatório (`id`, `title`, `category`, `mode`), garante unicidade de `id` e verifica se todos os placeholders existem no schema.
3. **Job `test` (Matriz `os: [ubuntu-latest, macos-latest]` × `neovim: [stable, nightly]`):**
   - Instala Neovim via `rhysd/action-setup-vim` (ou `neovim/setup-neovim`) + `mini.test`.
   - Executa `nvim --headless -u tests/minimal_init.lua -c "lua MiniTest.run()"` cobrindo:
     - Testes migrados (`utils_spec.lua`, `project_spec.lua`).
     - Parser YAML frontmatter e resolução de templates em 3 camadas (incluindo copy-on-write).
     - Presets (`edge_8gb` / `hackintosh_i5_7300u_8gb`), cálculo de `Context Budget` e política `single_active` (`keep_alive = 0`).
     - Política de segurança em 3 níveis (`denylist`, path traversal, undo de `edit_buffer_diff`).
     - Cliente Ollama e `decision` adapter com mocks determinísticos de `vim.system()`.

```yaml
# Contrato resumido de .github/workflows/ci.yml
name: CI
on:
  push:
    branches: [main]
  pull_request:

jobs:
  lint-and-format:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: JohnnyMorganz/stylua-action@v4
        with:
          args: --check lua tests plugin
      - uses: Kampfkarren/selene-action@v1
        with:
          args: lua tests plugin

  repo-hygiene:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - name: Check forbidden files and external runtime URLs
        run: |
          if find . -not -path './.git/*' \( -name $'Icon\r' -o -name '.DS_Store' \) | grep -q .; then
            echo "Forbidden macOS metadata files detected" && exit 1
          fi
      - name: Validate builtin prompt templates
        run: nvim --headless -u NONE -l tests/validate_prompts.lua

  test:
    strategy:
      fail-fast: false
      matrix:
        os: [ubuntu-latest, macos-latest]
        neovim: [stable, nightly]
    runs-on: ${{ matrix.os }}
    steps:
      - uses: actions/checkout@v4
      - uses: rhysd/action-setup-vim@v1
        with:
          neovim: true
          version: ${{ matrix.neovim }}
      - run: nvim --headless -u tests/minimal_init.lua -c "lua MiniTest.run()" -c "qa!"
```

### 10.2 Workflow de CD & Documentação (`.github/workflows/release.yml`)
1. **Release Please (`googleapis/release-please-action@v4`):**
   - Baseado em **Conventional Commits** (`feat:`, `fix:`, `refactor!:`, `docs:`).
   - Mantém automaticamente um PR de release, atualiza `CHANGELOG.md`, cria tags SemVer (`v2.0.0`, `v2.1.0`, etc.) e publica **GitHub Releases**.
2. **Geração Automática de Vimdoc (`kdheepak/panvimdoc`):**
   - Quando uma release é publicada (ou em commit de release), gera `doc/chatollama.txt` a partir do `README.md` / documentação oficial para que `:help chatollama` funcione nativamente no Neovim.

### 10.3 Governança Auxiliar
- `.github/dependabot.yml`: atualização semanal automática de versões das GitHub Actions.
- Templates de PR e Issue (`.github/PULL_REQUEST_TEMPLATE.md`, `.github/ISSUE_TEMPLATE/`) exigindo especificação do preset e saída de `:checkhealth chatollama`.

---

## 11. Roadmap Faseado & Critérios de Aceite

| Fase | Escopo Principal | Critérios de Aceite Objetivos |
| :--- | :--- | :--- |
| **Fase 0 — Fundação & Higiene** | Limpeza de arquivos `Icon\r`; remoção de `.github/workflows/default.yml`; criação de `ci.yml` (`StyLua`, `Selene`, `repo-hygiene`, `mini.test`); criação de `release.yml` | CI verde em `ubuntu-latest` e `macos-latest`; testes existentes rodando via `mini.test` |
| **Fase 1 — Core, Presets & Provedores** | Novo `config.lua` (v2.0); `presets/edge_8gb.lua` (`hackintosh_i5_7300u_8gb`); `health.lua`; `providers/ollama.lua` com `vim.system()` + NDJSON + `keep_alive = 0` | `:checkhealth chatollama` reporta CPU física (`2C`), RAM e Ollama; streaming `/api/chat` funcional sem `plenary.nvim` |
| **Fase 2 — Prompts Embutidos & CRUD** | Parser frontmatter YAML em Lua; migração das 15 ações + novos prompts para `prompts/**/*.md`; CRUD `:ChatOllama prompt ...`; hot-reload `BufWritePost` | Zero `curl` externo; edição de builtin executa copy-on-write e atualiza catálogo sem reiniciar Neovim |
| **Fase 3 — UI Nativa (Zero Deps)** | `ui/sidebar.lua`, `ui/diff.lua`, `ui/winbar.lua`, `ui/picker.lua`; remoção de `nui.nvim`, `plenary.nvim`, `telescope.nvim` | Plugin inicia sem nenhuma dependência externa; diff inline preserva undo nativo; startup `< 15 ms` |
| **Fase 4 — Harness & Code Agent** | `agent/loop.lua`, `agent/policy.lua`, 6 tools MVP, `context/budget.lua` e `@` refs atualizados | Loop respeita `max_steps = 5`, política de 3 níveis bloqueia `denylist` e pede confirmação em diffs e shell |
| **Fase 5 — Orquestração Liquid AI & Release v2.0** | `context/rag.lua` (`LFM2.5-embedding` sob demanda); `providers/decision.lua` (`d1`/`LFM2.5-encoder`); shims `vim.deprecate()`; docs + tag `v2.0.0` | Alternância `single_active` descarrega modelo anterior antes de carregar o próximo; release gerada pelo CD com `doc/chatollama.txt` |

---

## 12. Riscos Técnicos, Trade-offs & Mitigações

| Risco | Impacto | Probabilidade | Mitigação Arquitetural |
| :--- | :--- | :--- | :--- |
| **Pressão de RAM / Swap no macOS Sequoia (8 GB)** | Alto (lentidão extrema do sistema) | Alta se múltiplos modelos ficarem residentes | Política `single_active` com `keep_alive = 0`, verificação de `/api/ps` pré-inferência, `ram_budget_mb = 2200` e alerta claro no `:checkhealth` |
| **Thermal Throttling no `i5-7300U` (15W TDP)** | Médio (queda de `tok/s` após 20–30 s) | Alta em lotes longos | `num_thread = 2` (apenas núcleos físicos), `num_batch = 64`, `max_output_tokens = 768` e `Context Budget` enxuto |
| **Qualidade irregular de *tool calling* em modelos ~1.7B** | Médio (JSON malformado ou loops) | Média | Schema simplificado de 6 tools, reparo/validação tolerante de JSON de tool call, detecção de chamadas repetidas e limite `max_steps = 5` |
| **Suporte heterogêneo a `d1` / `LFM2.5-encoder` no Ollama** | Médio (usuário não consegue rodar `d1` direto no Ollama) | Média-Alta | Isolamento no adaptador `providers/decision.lua` + fallback gracioso em 3 níveis (heurística Lua + `LFM3` funcionam mesmo sem `d1`/`encoder`) |
| **Bugs sutis em parser YAML próprio em Lua** | Baixo-Médio | Baixa | Restringir schema de frontmatter ao subconjunto necessário (escalares, listas simples e mapas rasos) e cobrir 100% no CI (`repo-hygiene` + `mini.test`) |

local presets = require("chatollama.presets")

---@class ChatOllamaConfig
local M = {}

M.namespace_id = vim.api.nvim_create_namespace("ChatOllamaNS")

---@type table
M.options = {}

---@type string
M.active_preset = "edge_8gb"

---@type table
local user_non_preset_overrides = {}

---@param legacy table
---@param target table
local function apply_legacy_model_fields(legacy, target)
  if type(legacy) ~= "table" then
    return
  end
  if target.model == nil and legacy.model ~= nil then
    target.model = type(legacy.model) == "function" and legacy.model() or legacy.model
  end
  if target.temperature == nil and legacy.temperature ~= nil then
    target.temperature = legacy.temperature
  end
  if target.top_p == nil and legacy.top_p ~= nil then
    target.top_p = legacy.top_p
  end
  if target.max_output_tokens == nil and legacy.max_tokens ~= nil then
    target.max_output_tokens = legacy.max_tokens
  end
end

---@param options table
local function migrate_legacy_options(options)
  if type(options.openai_params) == "table" then
    vim.deprecate("openai_params", "models.chat", "2.1.0", "ChatOllama.nvim", false)
    options.models = options.models or {}
    options.models.chat = options.models.chat or {}
    apply_legacy_model_fields(options.openai_params, options.models.chat)
    options.openai_params = nil
  end

  if type(options.openai_edit_params) == "table" then
    vim.deprecate("openai_edit_params", "models.edit", "2.1.0", "ChatOllama.nvim", false)
    options.models = options.models or {}
    options.models.edit = options.models.edit or {}
    apply_legacy_model_fields(options.openai_edit_params, options.models.edit)
    options.openai_edit_params = nil
  end
end

---@param preset_name? string
---@param preset_opts? ChatOllamaPresetOpts
---@return table
function M.defaults(preset_name, preset_opts)
  local base = {
    preset = "edge_8gb",
    low_power = false,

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
        enabled = false,
        provider = "decision",
        base_url = "http://127.0.0.1:11435",
        timeout_ms = 10000,
      },
    },

    inference = {
      num_thread = 2,
      num_batch = 64,
      num_ctx = 4096,
      low_power_num_ctx = 2048,
      max_output_tokens = 768,
      keep_alive = "45s",
      memory_policy = "single_active",
      ram_budget_mb = 2200,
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
        auto_index = false,
      },
      shell_policy = {
        confirm = true,
        allowlist = { "git status", "git diff" },
        denylist = { "rm -rf", "sudo", "mkfs", "dd if=" },
      },
    },

    prompts = {
      enable_project_dir = false,
    },

    ui = {
      layout = "sidebar",
      width = 0.42,
      show_winbar = true,
      picker = "auto",
    },

    context = {
      lsp = {
        enabled = true,
        max_lines = 50,
      },
      project = {
        enabled = true,
        auto_detect = true,
        context_files = {
          ".ChatOllama.md",
          "AGENTS.md",
          ".cursorrules",
          ".github/copilot-instructions.md",
        },
      },
    },
  }

  local resolved_preset = presets.get(preset_name or base.preset, preset_opts)
  return vim.tbl_deep_extend("force", base, resolved_preset)
end

---@param options? table
---@return table
function M.setup(options)
  local user_opts = vim.deepcopy(options or {})
  migrate_legacy_options(user_opts)

  local canonical, err = presets.resolve_name(user_opts.preset)
  if not canonical then
    error(err)
  end

  local defaults = M.defaults(canonical, { low_power = user_opts.low_power == true })
  user_opts.preset = canonical

  user_non_preset_overrides = {
    providers = user_opts.providers and vim.deepcopy(user_opts.providers) or nil,
    prompts = user_opts.prompts and vim.deepcopy(user_opts.prompts) or nil,
    ui = user_opts.ui and vim.deepcopy(user_opts.ui) or nil,
    context = user_opts.context and vim.deepcopy(user_opts.context) or nil,
    shell_policy = user_opts.agent and user_opts.agent.shell_policy and vim.deepcopy(user_opts.agent.shell_policy)
      or nil,
  }

  M.options = vim.tbl_deep_extend("force", defaults, user_opts)
  M.active_preset = canonical
  return M.options
end

---@param name string
---@param opts? ChatOllamaPresetOpts
---@return string?, string?
function M.set_preset(name, opts)
  local canonical, err = presets.resolve_name(name)
  if not canonical then
    return nil, err
  end

  local low_power = opts and opts.low_power
  if low_power == nil then
    low_power = M.options.low_power == true
  end

  local next_opts = M.defaults(canonical, { low_power = low_power })
  next_opts.low_power = low_power

  if user_non_preset_overrides.providers then
    next_opts.providers = vim.tbl_deep_extend("force", next_opts.providers, user_non_preset_overrides.providers)
  end
  if user_non_preset_overrides.prompts then
    next_opts.prompts = vim.tbl_deep_extend("force", next_opts.prompts, user_non_preset_overrides.prompts)
  end
  if user_non_preset_overrides.ui then
    next_opts.ui = vim.tbl_deep_extend("force", next_opts.ui, user_non_preset_overrides.ui)
  end
  if user_non_preset_overrides.context then
    next_opts.context = vim.tbl_deep_extend("force", next_opts.context, user_non_preset_overrides.context)
  end
  if user_non_preset_overrides.shell_policy then
    next_opts.agent.shell_policy =
      vim.tbl_deep_extend("force", next_opts.agent.shell_policy, user_non_preset_overrides.shell_policy)
  end

  M.options = next_opts
  M.active_preset = canonical
  return canonical, nil
end

---@param role? "chat"|"edit"|"agent"|"embed"|"router"
---@return table
function M.get_model_config(role)
  if vim.tbl_isempty(M.options) then
    M.setup()
  end

  local r = role or "chat"
  local inf = M.options.inference or {}
  local model_cfg = (M.options.models and M.options.models[r]) or {}

  return vim.tbl_extend("force", {
    num_thread = inf.num_thread,
    num_batch = inf.num_batch,
    num_ctx = inf.num_ctx,
    max_output_tokens = inf.max_output_tokens,
    keep_alive = inf.keep_alive,
  }, model_cfg)
end

return M

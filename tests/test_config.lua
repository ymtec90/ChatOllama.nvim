local new_set = MiniTest.new_set
local expect = MiniTest.expect

local Config = require("chatollama.config")

local orig_deprecate

local T = new_set({
  hooks = {
    pre_case = function()
      orig_deprecate = vim.deprecate
      Config.options = {}
      Config.active_preset = "edge_8gb"
    end,
    post_case = function()
      vim.deprecate = orig_deprecate
    end,
  },
})

T["setup defaults to edge_8gb preset"] = function()
  local opts = Config.setup()
  expect.equality(opts.preset, "edge_8gb")
  expect.equality(Config.active_preset, "edge_8gb")
  expect.equality(opts.inference.num_thread, 2)
  expect.equality(opts.inference.num_ctx, 4096)
  expect.equality(opts.providers.ollama.base_url, "http://127.0.0.1:11434")
  expect.equality(opts.providers.decision.enabled, false)
  expect.equality(opts.prompts.enable_project_dir, false)
  expect.equality(opts.ui.layout, "sidebar")
  expect.equality(opts.basket.max_files, 8)
  expect.equality(opts.memory.enabled, true)
  expect.equality(opts.memory.storage, "data")
  expect.equality(opts.integrations.pm_agent.legacy_commands, false)
  expect.equality(opts.predefined_chat_gpt_prompts, nil)
end

T["setup resolves hackintosh_i5_7300u_8gb alias and user overrides"] = function()
  local opts = Config.setup({
    preset = "hackintosh_i5_7300u_8gb",
    low_power = true,
    ui = { width = 0.35 },
  })
  expect.equality(opts.preset, "edge_8gb")
  expect.equality(opts.inference.num_ctx, 2048)
  expect.equality(opts.ui.width, 0.35)
end

T["set_preset switches preset while preserving non-preset overrides"] = function()
  Config.setup({
    preset = "edge_8gb",
    ui = { layout = "float" },
    providers = { ollama = { base_url = "http://127.0.0.1:11439" } },
    integrations = { pm_agent = { legacy_commands = true } },
    memory = { storage = "workspace" },
  })

  local resolved, err = Config.set_preset("balanced_16gb", { low_power = false })
  expect.equality(err, nil)
  expect.equality(resolved, "balanced_16gb")
  expect.equality(Config.options.inference.memory_policy, "coexist_embed")
  expect.equality(Config.options.inference.num_ctx, 8192)
  expect.equality(Config.options.basket.max_files, 16)
  expect.equality(Config.options.agent.rag.project_max_files, 60)
  expect.equality(Config.options.ui.layout, "float")
  expect.equality(Config.options.providers.ollama.base_url, "http://127.0.0.1:11439")
  expect.equality(Config.options.integrations.pm_agent.legacy_commands, true)
  expect.equality(Config.options.memory.storage, "workspace")
end

T["set_preset rejects unknown preset name"] = function()
  Config.setup()
  local resolved, err = Config.set_preset("nonexistent")
  expect.equality(resolved, nil)
  expect.no_equality(err, nil)
  expect.equality(Config.active_preset, "edge_8gb")
end

T["get_model_config merges inference and role overrides"] = function()
  Config.setup({
    models = {
      edit = { model = "lfm3:1.7b-q4_0", temperature = 0.05 },
    },
  })

  local edit_cfg = Config.get_model_config("edit")
  expect.equality(edit_cfg.model, "lfm3:1.7b-q4_0")
  expect.equality(edit_cfg.temperature, 0.05)
  expect.equality(edit_cfg.num_thread, 2)
  expect.equality(edit_cfg.num_ctx, 4096)
  expect.equality(edit_cfg.keep_alive, "45s")
end

T["does not migrate removed legacy openai_params or openai_edit_params"] = function()
  local deprecations = {}
  ---@diagnostic disable-next-line: duplicate-set-field
  vim.deprecate = function(name, alternative)
    table.insert(deprecations, { name = name, alternative = alternative })
  end

  local opts = Config.setup({
    openai_params = {
      model = "qwen2.5-coder:3b",
      temperature = 0.3,
      max_tokens = 512,
    },
    openai_edit_params = {
      model = "lfm3:1.7b",
      temperature = 0.1,
    },
  })

  expect.equality(#deprecations, 0)
  expect.equality(opts.models.chat.model, "lfm3:1.7b-q4_K_M")
  expect.equality(opts.models.chat.temperature, 0.2)
  expect.equality(opts.models.chat.max_output_tokens, nil)
  expect.equality(opts.models.edit.model, "lfm3:1.7b-q4_K_M")
end

return T

local new_set = MiniTest.new_set
local expect = MiniTest.expect

local orig_notify
local orig_select
local orig_input
local created_bufs = {}

local T = new_set({
  hooks = {
    pre_case = function()
      orig_notify = vim.notify
      orig_select = vim.ui.select
      orig_input = vim.ui.input
      ---@diagnostic disable-next-line: duplicate-set-field
      vim.notify = function() end
    end,
    post_case = function()
      vim.notify = orig_notify
      vim.ui.select = orig_select
      vim.ui.input = orig_input
      require("chatollama.ui.sidebar").close()
      require("chatollama.ui.sidebar").clear()
      require("chatollama.providers").reset_state()
      require("tests.helpers.system_mock").restore()
      vim.fn.setqflist({}, "r")
      pcall(vim.cmd, "cclose")
      for _, b in ipairs(created_bufs) do
        if vim.api.nvim_buf_is_valid(b) then
          vim.api.nvim_buf_delete(b, { force = true })
        end
      end
      created_bufs = {}
    end,
  },
})

T["plugin registration and setup stay lazy and fast"] = function()
  package.loaded["chatollama"] = nil
  package.loaded["chatollama.commands"] = nil
  package.loaded["chatollama.ui.sidebar"] = nil
  package.loaded["chatollama.ui.basket"] = nil
  package.loaded["chatollama.providers"] = nil
  package.loaded["chatollama.memory"] = nil

  local t0 = vim.uv.hrtime()
  dofile("plugin/chatollama.lua")
  local chatollama = require("chatollama")
  local opts = chatollama.setup({ preset = "edge_8gb" })
  local elapsed_ms = (vim.uv.hrtime() - t0) / 1e6

  expect.equality(opts.preset, "edge_8gb")
  expect.equality(elapsed_ms < 50, true)
  expect.equality(package.loaded["chatollama.ui.sidebar"], nil)
  expect.equality(package.loaded["chatollama.ui.basket"], nil)
  expect.equality(package.loaded["chatollama.providers"], nil)
  expect.equality(package.loaded["chatollama.memory"], nil)

  local cmds = vim.api.nvim_get_commands({})
  expect.no_equality(cmds.ChatOllama, nil)
  expect.equality(cmds.ChatOllamaActAs, nil)
  expect.equality(cmds.ChatOllamaRun, nil)
  expect.equality(cmds.ChatOllamaEditWithInstructions, nil)
  expect.equality(cmds.ChatOllamaCompleteCode, nil)
  expect.equality(cmds.PMAgent, nil)
end

T["commands.complete provides contextual completions"] = function()
  require("chatollama").setup({ preset = "edge_8gb" })
  local commands = require("chatollama.commands")

  local root_comp = commands.complete("p", ":ChatOllama p")
  expect.equality(root_comp, { "prompt", "preset", "pm", "persona" })

  local ranged_comp = commands.complete("p", ":1,10ChatOllama p")
  expect.equality(ranged_comp, { "prompt", "preset", "pm", "persona" })

  local pm_comp = commands.complete("b", ":ChatOllama pm b")
  expect.equality(pm_comp, { "basket" })

  local basket_comp = commands.complete("r", ":ChatOllama basket r")
  expect.equality(basket_comp, { "remove", "review" })

  local preset_comp = commands.complete("hack", ":ChatOllama preset hack")
  expect.equality(preset_comp, { "hackintosh_i5_7300u_8gb" })

  local prompt_sub = commands.complete("e", ":ChatOllama prompt e")
  expect.equality(prompt_sub, { "edit" })

  local run_ids = commands.complete("fix_", ":ChatOllama run fix_")
  expect.equality(vim.tbl_contains(run_ids, "fix_bugs"), true)
end

T["commands.dispatch switches presets and reports status"] = function()
  require("chatollama").setup({ preset = "edge_8gb" })
  local commands = require("chatollama.commands")
  local notifications = {}
  ---@diagnostic disable-next-line: duplicate-set-field
  vim.notify = function(msg)
    table.insert(notifications, msg)
  end

  commands.dispatch({ fargs = { "preset", "balanced_16gb" } })
  expect.equality(require("chatollama.config").active_preset, "balanced_16gb")

  commands.dispatch({ fargs = { "status" } })
  expect.equality(notifications[#notifications]:match("preset=balanced_16gb") ~= nil, true)
  expect.equality(notifications[#notifications]:match("ctx=8192") ~= nil, true)
  expect.equality(notifications[#notifications]:match("budget=8192 MB") ~= nil, true)
end

T["commands.dispatch models marks resident models from /api/ps"] = function()
  require("chatollama").setup({ preset = "edge_8gb" })
  local commands = require("chatollama.commands")
  local system_mock = require("tests.helpers.system_mock")

  system_mock.install(function(cmd)
    local url = cmd[#cmd]
    if url:match("/api/tags$") then
      return { code = 0, stdout = '{"models":[{"name":"lfm3:1.7b-q4_K_M","size":1153433600}]}' }
    elseif url:match("/api/ps$") then
      return { code = 0, stdout = '{"models":[{"name":"lfm3:1.7b-q4_K_M","size":1258291200}]}' }
    end
    return { code = 1 }
  end)

  local formatted_labels = {}
  ---@diagnostic disable-next-line: duplicate-set-field
  vim.ui.select = function(items, opts, cb)
    for _, item in ipairs(items) do
      table.insert(formatted_labels, opts.format_item(item))
    end
    cb(items[1])
  end

  commands.dispatch({ fargs = { "models" } })
  vim.wait(500, function()
    return #formatted_labels > 0
  end, 10)

  expect.equality(#formatted_labels, 1)
  expect.equality(formatted_labels[1]:match("%[resident%]") ~= nil, true)
end

T["commands.dispatch edit opens native diff preview with fence stripping"] = function()
  require("chatollama").setup({ preset = "edge_8gb" })
  local commands = require("chatollama.commands")
  local system_mock = require("tests.helpers.system_mock")

  local bufnr = vim.api.nvim_create_buf(true, false)
  table.insert(created_bufs, bufnr)
  vim.api.nvim_set_current_buf(bufnr)
  vim.api.nvim_set_option_value("filetype", "lua", { buf = bufnr })
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { "local x = 1" })

  system_mock.install(function(cmd)
    if cmd[#cmd]:match("/api/ps$") then
      return { code = 0, stdout = '{"models":[]}' }
    end
    return {
      code = 0,
      chunks = {
        '{"message":{"content":"```lua\\nlocal x = 42\\n```"}}\n',
        '{"done":true,"eval_count":4,"eval_duration":400000000}\n',
      },
    }
  end)

  commands.dispatch({ fargs = { "edit", "set x to 42" } })

  local ns = vim.api.nvim_create_namespace("ChatOllamaDiffNS")
  vim.wait(500, function()
    return #vim.api.nvim_buf_get_extmarks(bufnr, ns, 0, -1, {}) > 0
  end, 10)

  local marks = vim.api.nvim_buf_get_extmarks(bufnr, ns, 0, -1, {})
  expect.equality(#marks > 0, true)
  -- Accept all via buffer keymap 'A'
  vim.api.nvim_feedkeys("A", "x", false)
  expect.equality(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), { "local x = 42" })
end

T["removed v1 commands and Lua methods are not exposed"] = function()
  local chatollama = require("chatollama")
  chatollama.setup({ preset = "edge_8gb" })
  dofile("plugin/chatollama.lua")

  local cmds = vim.api.nvim_get_commands({})
  expect.equality(cmds.ChatOllamaActAs, nil)
  expect.equality(cmds.ChatOllamaEditWithInstructions, nil)
  expect.equality(cmds.ChatOllamaRun, nil)
  expect.equality(cmds.ChatOllamaCompleteCode, nil)

  expect.equality(chatollama.openChat, nil)
  expect.equality(chatollama.selectAwesomePrompt, nil)
  expect.equality(chatollama.edit_with_instructions, nil)
  expect.equality(chatollama.run_action, nil)
  expect.equality(chatollama.complete_code, nil)
end

T["commands.dispatch run supports quick_fix strategy for code_readability_analysis"] = function()
  require("chatollama").setup({ preset = "edge_8gb" })
  local commands = require("chatollama.commands")
  local system_mock = require("tests.helpers.system_mock")

  local bufnr = vim.api.nvim_create_buf(true, false)
  table.insert(created_bufs, bufnr)
  vim.api.nvim_set_current_buf(bufnr)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { "local a = 1", "local b = 2" })

  local sent_prompt = nil
  system_mock.install(function(cmd, opts)
    if cmd[#cmd]:match("/api/ps$") then
      return { code = 0, stdout = '{"models":[]}' }
    end
    local decoded = opts.stdin and vim.json.decode(opts.stdin) or nil
    sent_prompt = decoded and decoded.messages and decoded.messages[1] and decoded.messages[1].content or nil
    return {
      code = 0,
      chunks = {
        '{"message":{"content":"1|Rename variable a\\n2|Extract helper"}}\n',
        '{"done":true,"eval_count":8,"eval_duration":500000000}\n',
      },
    }
  end)

  commands.dispatch({ fargs = { "run", "code_readability_analysis" } })

  vim.wait(500, function()
    return #vim.fn.getqflist() == 2
  end, 10)

  assert(sent_prompt, "expected quick_fix request prompt")
  expect.equality(sent_prompt:match("1 local a = 1") ~= nil, true)
  local qf = vim.fn.getqflist()
  expect.equality(#qf, 2)
  expect.equality(qf[1].bufnr, bufnr)
  expect.equality(qf[1].lnum, 1)
  expect.equality(qf[1].text, "Rename variable a")
  expect.equality(qf[2].lnum, 2)
  expect.equality(qf[2].text, "Extract helper")
end

T["commands.dispatch run architecture_reviewer forwards restricted tools and user_input"] = function()
  require("chatollama").setup({ preset = "edge_8gb" })
  local commands = require("chatollama.commands")
  local system_mock = require("tests.helpers.system_mock")

  local captured_body = nil
  system_mock.install(function(cmd, opts)
    if cmd[#cmd]:match("/api/ps$") then
      return { code = 0, stdout = '{"models":[]}' }
    end
    captured_body = opts.stdin and vim.json.decode(opts.stdin) or nil
    return {
      code = 0,
      chunks = { '{"message":{"content":"Audit complete."}}\n', '{"done":true}\n' },
    }
  end)

  commands.dispatch({ fargs = { "run", "architecture_reviewer", "inspect", "providers" } })

  vim.wait(500, function()
    local st = require("chatollama.ui.sidebar").get_state()
    return st.active_stream == nil and captured_body ~= nil
  end, 10)

  assert(captured_body, "expected agent payload")
  local names = {}
  for _, t in ipairs(captured_body.tools or {}) do
    table.insert(names, t["function"].name)
  end
  expect.equality(names, { "read_file", "search_grep", "list_files" })

  local last_msg = captured_body.messages[#captured_body.messages].content
  expect.equality(last_msg:match("inspect providers") ~= nil, true)
end

T["commands.dispatch stop unloads across decision and coexist_embed providers"] = function()
  require("chatollama").setup({ preset = "balanced_16gb" })
  local commands = require("chatollama.commands")
  local providers = require("chatollama.providers")
  local system_mock = require("tests.helpers.system_mock")

  local calls = {}
  system_mock.install(function(cmd, opts)
    local url = cmd[#cmd]
    table.insert(calls, { url = url, body = opts.stdin and vim.json.decode(opts.stdin) or nil })
    return { code = 0, stdout = '{"done":true}' }
  end)

  providers.state.active_model = "d1-omni:600m"
  providers.state.active_role = "router"
  providers.state.active_provider = "decision"
  providers.state.resident_by_group = {
    embed = "lfm2.5-embedding:350m",
    router = "d1-omni:600m",
  }
  providers.state.resident_provider_by_group = {
    embed = "ollama",
    router = "decision",
  }

  commands.dispatch({ fargs = { "stop" } })

  vim.wait(500, function()
    return #calls >= 2 and providers.state.active_model == nil
  end, 10)

  expect.equality(providers.state.active_model, nil)
  expect.equality(providers.state.resident_by_group, {})
  local urls = {}
  for _, c in ipairs(calls) do
    urls[c.url] = c.body and c.body.model
  end
  expect.equality(urls["http://127.0.0.1:11435/unload"], "d1-omni:600m")
  expect.equality(urls["http://127.0.0.1:11434/api/chat"], "lfm2.5-embedding:350m")
end

T["commands.dispatch models warns on ram_budget_mb overflow and caps num_ctx via /api/show"] = function()
  local Config = require("chatollama.config")
  Config.setup({ preset = "edge_8gb" })
  local commands = require("chatollama.commands")
  local system_mock = require("tests.helpers.system_mock")

  local warnings = {}
  ---@diagnostic disable-next-line: duplicate-set-field
  vim.notify = function(msg, level)
    if level == vim.log.levels.WARN then
      table.insert(warnings, msg)
    end
  end

  ---@diagnostic disable-next-line: duplicate-set-field
  vim.ui.select = function(items, _opts, cb)
    cb(items[1])
  end

  system_mock.install(function(cmd)
    local url = cmd[#cmd]
    if url:match("/api/tags$") then
      return {
        code = 0,
        stdout = '{"models":[{"name":"heavy:7b","size":4718592000}]}',
      }
    elseif url:match("/api/ps$") then
      return { code = 0, stdout = '{"models":[]}' }
    elseif url:match("/api/show$") then
      return {
        code = 0,
        stdout = '{"details":{"family":"llama"},"model_info":{"llama.context_length":2048}}',
      }
    end
    return { code = 1 }
  end)

  commands.dispatch({ fargs = { "models" } })

  vim.wait(500, function()
    return Config.options.inference.num_ctx == 2048 and #warnings >= 1
  end, 10)

  expect.equality(Config.options.models.chat.model, "heavy:7b")
  expect.equality(Config.options.inference.num_ctx, 2048)
  expect.equality(#warnings >= 1, true)
  expect.equality(warnings[1]:match("ram_budget_mb") ~= nil, true)
end

return T

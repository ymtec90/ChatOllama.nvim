local new_set = MiniTest.new_set
local expect = MiniTest.expect

local orig_deprecate
local orig_notify
local orig_select
local created_bufs = {}

local T = new_set({
  hooks = {
    pre_case = function()
      orig_deprecate = vim.deprecate
      orig_notify = vim.notify
      orig_select = vim.ui.select
      ---@diagnostic disable-next-line: duplicate-set-field
      vim.notify = function() end
    end,
    post_case = function()
      vim.deprecate = orig_deprecate
      vim.notify = orig_notify
      vim.ui.select = orig_select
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
  package.loaded["chatollama.providers"] = nil

  local t0 = vim.uv.hrtime()
  dofile("plugin/chatollama.lua")
  local chatollama = require("chatollama")
  local opts = chatollama.setup({ preset = "edge_8gb" })
  local elapsed_ms = (vim.uv.hrtime() - t0) / 1e6

  expect.equality(opts.preset, "edge_8gb")
  expect.equality(elapsed_ms < 50, true)
  expect.equality(package.loaded["chatollama.ui.sidebar"], nil)
  expect.equality(package.loaded["chatollama.providers"], nil)

  local cmds = vim.api.nvim_get_commands({})
  expect.no_equality(cmds.ChatOllama, nil)
  expect.no_equality(cmds.ChatOllamaActAs, nil)
  expect.no_equality(cmds.ChatOllamaRun, nil)
  expect.no_equality(cmds.ChatOllamaEditWithInstructions, nil)
  expect.no_equality(cmds.ChatOllamaCompleteCode, nil)
end

T["commands.complete provides contextual completions"] = function()
  require("chatollama").setup({ preset = "edge_8gb" })
  local commands = require("chatollama.commands")

  local root_comp = commands.complete("p", ":ChatOllama p")
  expect.equality(root_comp, { "prompt", "preset" })

  local ranged_comp = commands.complete("p", ":1,10ChatOllama p")
  expect.equality(ranged_comp, { "prompt", "preset" })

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

T["legacy v1 commands and methods emit vim.deprecate shims"] = function()
  local chatollama = require("chatollama")
  chatollama.setup({ preset = "edge_8gb" })
  dofile("plugin/chatollama.lua")

  local deprecated = {}
  ---@diagnostic disable-next-line: duplicate-set-field
  vim.deprecate = function(name, alt)
    table.insert(deprecated, { name = name, alt = alt })
  end
  ---@diagnostic disable-next-line: duplicate-set-field
  vim.ui.select = function(_items, _opts, cb)
    cb(nil)
  end

  vim.cmd("ChatOllamaActAs")
  chatollama.openChat()
  chatollama.selectAwesomePrompt()

  expect.equality(#deprecated, 3)
  expect.equality(deprecated[1].name, ":ChatOllamaActAs")
  expect.equality(deprecated[2].name, "require('chatollama').openChat()")
  expect.equality(deprecated[3].name, "require('chatollama').selectAwesomePrompt()")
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

return T

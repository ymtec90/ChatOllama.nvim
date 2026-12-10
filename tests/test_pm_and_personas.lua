local new_set = MiniTest.new_set
local expect = MiniTest.expect

local Config = require("chatollama.config")
local prompts = require("chatollama.prompts")
local commands = require("chatollama.commands")
local sidebar = require("chatollama.ui.sidebar")
local basket = require("chatollama.context.basket")
local system_mock = require("tests.helpers.system_mock")

local orig_notify
local orig_select
local orig_input

local function clear_legacy_pm_commands()
  for _, name in ipairs({ "PMAgent", "PMReview", "PMAdd", "PMBasket", "PMProject", "PMAction" }) do
    pcall(vim.api.nvim_del_user_command, name)
  end
end

local T = new_set({
  hooks = {
    pre_case = function()
      orig_notify = vim.notify
      orig_select = vim.ui.select
      orig_input = vim.ui.input
      ---@diagnostic disable-next-line: duplicate-set-field
      vim.notify = function() end
      clear_legacy_pm_commands()
      Config.setup({ preset = "edge_8gb" })
      prompts.reload()
      basket.clear({ all = true })
    end,
    post_case = function()
      vim.notify = orig_notify
      vim.ui.select = orig_select
      vim.ui.input = orig_input
      clear_legacy_pm_commands()
      sidebar.close()
      sidebar.clear()
      basket.clear({ all = true })
      require("chatollama.providers").reset_state()
      system_mock.restore()
    end,
  },
})

T["builtin PM/Tech Lead persona templates load cleanly"] = function()
  local list = prompts.list({ category = "persona" })
  local ids = {}
  for _, tpl in ipairs(list) do
    ids[tpl.id] = tpl
  end

  local expected = {
    "pm_tech_lead",
    "pm_code_review",
    "pm_architecture",
    "pm_task_breakdown",
    "pm_tdd_planning",
    "pm_tech_debt",
  }
  for _, id in ipairs(expected) do
    expect.no_equality(ids[id], nil)
  end
  expect.equality(ids.pm_architecture.meta.mode, "agent")
  expect.equality(ids.pm_architecture.meta.tools, { "read_file", "search_grep", "list_files" })
end

T["persona subcommand activates persona in sidebar and renders winbar badge"] = function()
  sidebar.open({ mode = "chat" })
  commands.dispatch({ fargs = { "persona", "pm_tech_lead" } })

  expect.equality(sidebar.get_persona(), "pm_tech_lead")
  local st = sidebar.get_state()
  local wb = vim.api.nvim_get_option_value("winbar", { win = st.chat_win })
  expect.equality(wb:match("@pm_tech_lead") ~= nil, true)

  local sent_system = nil
  system_mock.install(function(cmd, opts)
    if cmd[#cmd]:match("/api/ps$") then
      return { code = 0, stdout = '{"models":[]}' }
    end
    local body = opts.stdin and vim.json.decode(opts.stdin) or nil
    if body and body.messages and body.messages[1] and body.messages[1].role == "system" then
      sent_system = body.messages[1].content
    end
    return {
      code = 0,
      chunks = { '{"message":{"content":"Plan ready."}}\n{"done":true}\n' },
    }
  end)

  sidebar.send("Break down feature X")
  vim.wait(500, function()
    return sent_system ~= nil and sidebar.get_state().active_stream == nil
  end, 10)

  assert(sent_system, "expected system prompt")
  expect.equality(sent_system:match("Senior Tech Lead") ~= nil, true)
  expect.equality(sent_system:match("{{input}}"), nil)

  -- Reopening after clear(persist=false) restores persisted session & persona into chat_buf
  sidebar.close()
  sidebar.clear({ persist = false })
  sidebar.open({ mode = "chat" })
  expect.equality(sidebar.get_persona(), "pm_tech_lead")
  local restored = table.concat(vim.api.nvim_buf_get_lines(sidebar.get_state().chat_buf, 0, -1, false), "\n")
  expect.equality(restored:match("Break down feature X") ~= nil, true)
  expect.equality(restored:match("Plan ready%.") ~= nil, true)
end

T["pm chat and pm action execute workflows via commands.dispatch"] = function()
  local captured_msgs = nil
  system_mock.install(function(cmd, opts)
    if cmd[#cmd]:match("/api/ps$") then
      return { code = 0, stdout = '{"models":[]}' }
    end
    local body = opts.stdin and vim.json.decode(opts.stdin) or nil
    captured_msgs = body and body.messages or nil
    return {
      code = 0,
      chunks = { '{"message":{"content":"Stories ready."}}\n{"done":true}\n' },
    }
  end)

  commands.dispatch({ fargs = { "pm", "action", "pm_task_breakdown", "Build", "JWT", "auth" } })
  vim.wait(500, function()
    return captured_msgs ~= nil and sidebar.get_state().active_stream == nil
  end, 10)

  assert(captured_msgs, "expected payload")
  local last = captured_msgs[#captured_msgs].content
  expect.equality(last:match("Build JWT auth") ~= nil, true)
  expect.equality(last:match("User Stories") ~= nil, true)
end

T["legacy :PM* commands are absent by default and registered only when opted in"] = function()
  require("chatollama").setup({ preset = "edge_8gb" })
  local cmds_default = vim.api.nvim_get_commands({})
  expect.equality(cmds_default.PMAgent, nil)
  expect.equality(cmds_default.PMBasket, nil)

  require("chatollama").setup({
    preset = "edge_8gb",
    integrations = { pm_agent = { legacy_commands = true } },
  })
  local cmds_opt = vim.api.nvim_get_commands({})
  expect.no_equality(cmds_opt.PMAgent, nil)
  expect.no_equality(cmds_opt.PMReview, nil)
  expect.no_equality(cmds_opt.PMAdd, nil)
  expect.no_equality(cmds_opt.PMBasket, nil)
  expect.no_equality(cmds_opt.PMProject, nil)
  expect.no_equality(cmds_opt.PMAction, nil)
end

return T

local new_set = MiniTest.new_set
local expect = MiniTest.expect

local Config = require("chatollama.config")
local providers = require("chatollama.providers")
local sidebar = require("chatollama.ui.sidebar")
local system_mock = require("tests.helpers.system_mock")

local orig_select
local orig_notify

local T = new_set({
  hooks = {
    pre_case = function()
      orig_select = vim.ui.select
      orig_notify = vim.notify
      ---@diagnostic disable-next-line: duplicate-set-field
      vim.notify = function() end
      Config.setup({ preset = "edge_8gb" })
      providers.reset_state()
    end,
    post_case = function()
      vim.ui.select = orig_select
      vim.notify = orig_notify
      sidebar.stop()
      sidebar.close()
      sidebar.clear()
      system_mock.restore()
      providers.reset_state()
    end,
  },
})

T["opens, toggles layout sidebar <-> float, and closes without external plugins"] = function()
  expect.equality(sidebar.is_open(), false)
  sidebar.open({ layout = "sidebar" })
  expect.equality(sidebar.is_open(), true)
  local st = sidebar.get_state()
  expect.equality(st.layout, "sidebar")
  expect.equality(vim.api.nvim_get_option_value("filetype", { buf = st.chat_buf }), "markdown")
  expect.equality(vim.api.nvim_get_option_value("foldmethod", { win = st.chat_win }), "marker")

  local next_layout = sidebar.toggle_layout()
  expect.equality(next_layout, "float")
  expect.equality(sidebar.is_open(), true)

  expect.equality(sidebar.toggle(), false)
  expect.equality(sidebar.is_open(), false)
end

T["renders messages, collapsible tool fold blocks, and input completion"] = function()
  sidebar.open()
  sidebar.append_tool_block("read_file", "line1\nline2", "output")
  local buf = sidebar.get_state().chat_buf
  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  local joined = table.concat(lines, "\n")
  expect.equality(joined:match("<!%-%- fold:start %-%->") ~= nil, true)
  expect.equality(joined:match("%*%*Tool output:%*%* `read_file`") ~= nil, true)
  expect.equality(joined:match("<!%-%- fold:end %-%->") ~= nil, true)

  expect.equality(sidebar.complete_input("@d"), { "@diagnostics" })
  expect.equality(sidebar.complete_input("/s"), { "/save", "/stop" })
  local omni = vim.api.nvim_get_option_value("omnifunc", { buf = sidebar.get_state().input_buf })
  expect.equality(omni:match("sidebar'.omnifunc$") ~= nil, true)

  local input_win = sidebar.get_state().input_win
  local input_buf = sidebar.get_state().input_buf
  assert(input_win and input_buf, "expected input_win and input_buf")
  vim.api.nvim_set_current_win(input_win)
  vim.api.nvim_buf_set_lines(input_buf, 0, -1, false, { "check @f" })
  vim.api.nvim_win_set_cursor(input_win, { 1, 8 })
  expect.equality(sidebar.omnifunc(1, ""), 6)
  expect.equality(sidebar.omnifunc(0, "@f"), { "@file:" })

  sidebar.send("/agent")
  expect.equality(sidebar.get_state().mode, "agent")
  sidebar.send("/chat")
  expect.equality(sidebar.get_state().mode, "chat")
  sidebar.send("/preset balanced_16gb")
  expect.equality(require("chatollama.config").active_preset, "balanced_16gb")

  local preset_picker_opened = false
  ---@diagnostic disable-next-line: duplicate-set-field
  vim.ui.select = function(items, _opts, cb)
    preset_picker_opened = true
    for _, item in ipairs(items) do
      if item.name == "edge_8gb" then
        cb(item)
        return
      end
    end
    cb(nil)
  end
  sidebar.send("/preset")
  expect.equality(preset_picker_opened, true)
  expect.equality(require("chatollama.config").active_preset, "edge_8gb")
end

T["streams chat response via providers and updates winbar metrics"] = function()
  system_mock.install(function(cmd)
    local url = cmd[#cmd]
    if url:match("/api/ps$") then
      return { code = 0, stdout = '{"models":[]}' }
    elseif url:match("/api/chat$") then
      return {
        code = 0,
        chunks = {
          '{"message":{"role":"assistant","content":"Hello "}}\n',
          '{"message":{"role":"assistant","content":"world!"}}\n',
          '{"done":true,"eval_count":10,"eval_duration":1000000000}\n',
        },
      }
    end
    return { code = 1 }
  end)

  sidebar.open()
  sidebar.send("Explain Lua tables")

  vim.wait(500, function()
    local st = sidebar.get_state()
    return st.active_stream == nil and #st.messages >= 2
  end, 10)

  local st = sidebar.get_state()
  expect.equality(#st.messages, 2)
  expect.equality(st.messages[2].content, "Hello world!")
  local wb = vim.api.nvim_get_option_value("winbar", { win = st.chat_win })
  expect.equality(wb:match("10%.0 tok/s") ~= nil, true)
end

T["stop cancels active stream safely"] = function()
  system_mock.install(function(cmd)
    local url = cmd[#cmd]
    if url:match("/api/ps$") then
      return { code = 0, stdout = '{"models":[]}' }
    end
    return { code = 0, chunks = { '{"message":{"content":"partial"}}\n' } }
  end)

  sidebar.open()
  sidebar.send("Long task")
  sidebar.stop()
  local st = sidebar.get_state()
  expect.equality(st.active_stream, nil)
  expect.equality(st.status, "stopped")
end

T["sidebar resolves @buffer against source_buf rather than empty input_buf"] = function()
  local code_buf = vim.api.nvim_create_buf(true, false)
  vim.api.nvim_set_current_buf(code_buf)
  vim.api.nvim_buf_set_lines(code_buf, 0, -1, false, { "local from_code_buf = 123" })

  local captured_user_msg = nil
  system_mock.install(function(cmd, opts)
    local url = cmd[#cmd]
    if url:match("/api/ps$") then
      return { code = 0, stdout = '{"models":[]}' }
    end
    local body = vim.json.decode(opts.stdin)
    captured_user_msg = body
      and body.messages
      and body.messages[#body.messages]
      and body.messages[#body.messages].content
    return {
      code = 0,
      chunks = { '{"message":{"content":"Got buffer"}}\n', '{"done":true}\n' },
    }
  end)

  sidebar.open({ mode = "chat" })
  sidebar.send("Inspect @buffer")

  vim.wait(500, function()
    local st = sidebar.get_state()
    return st.active_stream == nil and #st.messages >= 2
  end, 10)

  sidebar.close()
  vim.api.nvim_buf_delete(code_buf, { force = true })
  assert(captured_user_msg, "expected outgoing user message")
  expect.equality(captured_user_msg:match("from_code_buf = 123") ~= nil, true)
end

T["winbar updates ctx from prompt_eval_count and renders RAM telemetry"] = function()
  system_mock.install(function(cmd)
    local url = cmd[#cmd]
    if url:match("/api/ps$") then
      return { code = 0, stdout = '{"models":[{"name":"lfm3:1.7b-q4_K_M","size":1363148800}]}' }
    elseif url:match("/api/chat$") then
      return {
        code = 0,
        chunks = {
          '{"message":{"role":"assistant","content":"Done"}}\n',
          '{"done":true,"prompt_eval_count":1300,"eval_count":100,"eval_duration":500000000}\n',
        },
      }
    end
    return { code = 1 }
  end)

  sidebar.open()
  sidebar.send("Explain")

  vim.wait(500, function()
    local st = sidebar.get_state()
    return st.active_stream == nil and #st.messages >= 2
  end, 10)

  local st = sidebar.get_state()
  local wb = vim.api.nvim_get_option_value("winbar", { win = st.chat_win })
  expect.equality(wb:match("ctx 1%.4k/4%.1k") ~= nil, true)
  expect.equality(wb:match("RAM ~1%.3 GB") ~= nil, true)
end

T["agent mode winbar restores step status after on_transition and on_chunk"] = function()
  local seen_statuses = {}
  local orig_set_status = sidebar.set_status
  ---@diagnostic disable-next-line: duplicate-set-field
  sidebar.set_status = function(text)
    table.insert(seen_statuses, text)
    orig_set_status(text)
  end

  providers.state.active_model = "old-embed:350m"
  providers.state.active_provider = "ollama"

  system_mock.install(function(cmd, opts)
    local url = cmd[#cmd]
    if url:match("/api/ps$") then
      return { code = 0, stdout = '{"models":[]}' }
    end
    local body = opts.stdin and vim.json.decode(opts.stdin) or nil
    if body and body.keep_alive == 0 then
      return { code = 0, stdout = '{"done":true}' }
    end
    return {
      code = 0,
      chunks = {
        '{"message":{"role":"assistant","content":"Answer"}}\n',
        '{"done":true,"eval_count":5,"eval_duration":500000000}\n',
      },
    }
  end)

  sidebar.open({ mode = "agent" })
  sidebar.send("Fix bug", { role = "agent" })

  vim.wait(500, function()
    local st = sidebar.get_state()
    return st.active_stream == nil and #st.messages >= 2
  end, 10)

  sidebar.set_status = orig_set_status
  local joined = table.concat(seen_statuses, "|")
  expect.equality(joined:match("unloading old%-embed:350m %-> loading") ~= nil, true)
  expect.equality(joined:match("agent step 1/5") ~= nil, true)
end

return T

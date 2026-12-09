local new_set = MiniTest.new_set
local expect = MiniTest.expect

local Config = require("chatollama.config")
local agent = require("chatollama.agent")
local providers = require("chatollama.providers")
local sidebar = require("chatollama.ui.sidebar")
local system_mock = require("tests.helpers.system_mock")

local tmp_dirs = {}

local function make_workspace(files)
  local root = vim.fn.tempname()
  vim.fn.mkdir(root, "p")
  table.insert(tmp_dirs, root)
  for rel, content in pairs(files or {}) do
    local full = root .. "/" .. rel
    vim.fn.mkdir(vim.fn.fnamemodify(full, ":h"), "p")
    local fd = assert(io.open(full, "w"), "unable to write workspace file")
    fd:write(content)
    fd:close()
  end
  return root
end

local T = new_set({
  hooks = {
    pre_case = function()
      Config.setup({ preset = "edge_8gb" })
      providers.reset_state()
    end,
    post_case = function()
      sidebar.stop()
      sidebar.close()
      sidebar.clear()
      system_mock.restore()
      providers.reset_state()
      for _, d in ipairs(tmp_dirs) do
        vim.fn.delete(d, "rf")
      end
      tmp_dirs = {}
    end,
  },
})

T["executes multi-step tool call and returns final answer"] = function()
  local root = make_workspace({ ["hello.lua"] = "return 'world'\n" })
  local chat_turns = 0

  system_mock.install(function(cmd, opts)
    local url = cmd[#cmd]
    if url:match("/api/ps$") then
      return { code = 0, stdout = '{"models":[]}' }
    end
    local body = vim.json.decode(opts.stdin)
    if body.keep_alive == 0 then
      return { code = 0, stdout = '{"done":true}' }
    end

    chat_turns = chat_turns + 1
    if chat_turns == 1 then
      local tc_json = vim.json.encode({
        message = {
          role = "assistant",
          content = "",
          tool_calls = {
            { ["function"] = { name = "read_file", arguments = { path = "hello.lua" } } },
          },
        },
      })
      return {
        code = 0,
        chunks = {
          tc_json .. "\n",
          '{"done":true,"eval_count":5,"eval_duration":500000000}\n',
        },
      }
    end

    local tool_obs_seen = false
    for _, m in ipairs(body.messages or {}) do
      if m.role == "tool" and m.content and m.content:match("return 'world'") then
        tool_obs_seen = true
      end
    end
    assert(tool_obs_seen, "expected tool observation in turn 2 messages")

    return {
      code = 0,
      chunks = {
        '{"message":{"role":"assistant","content":"The file returns world."}}\n',
        '{"done":true,"eval_count":8,"eval_duration":500000000}\n',
      },
    }
  end)

  ---@type table?
  local done_res = nil
  agent.run({
    prompt = "Inspect hello.lua",
    workspace_root = root,
  }, {
    on_done = function(res)
      done_res = res
    end,
  })

  vim.wait(1000, function()
    return done_res ~= nil
  end, 10)
  assert(done_res, "expected agent completion result")
  expect.equality(done_res.reason, "completed")
  expect.equality(done_res.steps, 2)
  expect.equality(done_res.content, "The file returns world.")
  expect.equality(#done_res.tool_history, 1)
  expect.equality(done_res.tool_history[1].call.name, "read_file")
end

T["stops cleanly at max_steps = 5"] = function()
  local root = make_workspace({})
  local step_files = {}
  for i = 1, 6 do
    step_files[string.format("f%d.txt", i)] = "ok"
  end
  for rel, content in pairs(step_files) do
    local fd = assert(io.open(root .. "/" .. rel, "w"), "unable to write step file")
    fd:write(content)
    fd:close()
  end

  local turn = 0
  system_mock.install(function(cmd)
    if cmd[#cmd]:match("/api/ps$") then
      return { code = 0, stdout = '{"models":[]}' }
    end
    turn = turn + 1
    local tc_json = vim.json.encode({
      message = {
        role = "assistant",
        content = "",
        tool_calls = {
          { ["function"] = { name = "read_file", arguments = { path = string.format("f%d.txt", turn) } } },
        },
      },
    })
    return {
      code = 0,
      chunks = { tc_json .. "\n", '{"done":true}\n' },
    }
  end)

  ---@type table?
  local done_res = nil
  agent.run({
    prompt = "Keep reading",
    workspace_root = root,
  }, {
    on_done = function(res)
      done_res = res
    end,
  })

  vim.wait(1000, function()
    return done_res ~= nil
  end, 10)
  assert(done_res, "expected max_steps termination")
  expect.equality(done_res.reason, "max_steps")
  expect.equality(done_res.steps, 5)
  expect.equality(turn, 5)
end

T["breaks infinite loops when identical tool call repeats and supports JSON text fallback"] = function()
  local root = make_workspace({ ["same.txt"] = "data" })

  system_mock.install(function(cmd)
    if cmd[#cmd]:match("/api/ps$") then
      return { code = 0, stdout = '{"models":[]}' }
    end
    -- Model emits tool call as JSON inside message.content (1.7B tolerance path)
    local json_text = '```json\n{"name":"read_file","arguments":{"path":"same.txt"}}\n```'
    local msg_line = vim.json.encode({ message = { role = "assistant", content = json_text } })
    return {
      code = 0,
      chunks = { msg_line .. "\n", '{"done":true}\n' },
    }
  end)

  ---@type table?
  local done_res = nil
  agent.run({
    prompt = "Read same file repeatedly",
    workspace_root = root,
  }, {
    on_done = function(res)
      done_res = res
    end,
  })

  vim.wait(1000, function()
    return done_res ~= nil
  end, 10)
  assert(done_res, "expected repeated_tool_call termination")
  expect.equality(done_res.reason, "repeated_tool_call")
  expect.equality(done_res.steps, 2)
  expect.equality(#done_res.tool_history, 1)
end

T["sidebar in agent mode renders collapsible tool call blocks"] = function()
  local root = make_workspace({ ["note.txt"] = "sidebar test" })
  local orig_cwd = vim.fn.getcwd()
  vim.api.nvim_set_current_dir(root)

  local turn = 0
  system_mock.install(function(cmd)
    if cmd[#cmd]:match("/api/ps$") then
      return { code = 0, stdout = '{"models":[]}' }
    end
    turn = turn + 1
    if turn == 1 then
      local tc_json = vim.json.encode({
        message = {
          role = "assistant",
          content = "",
          tool_calls = {
            { ["function"] = { name = "read_file", arguments = { path = "note.txt" } } },
          },
        },
      })
      return { code = 0, chunks = { tc_json .. "\n", '{"done":true}\n' } }
    end
    return {
      code = 0,
      chunks = { '{"message":{"content":"Done inspecting note."}}\n', '{"done":true}\n' },
    }
  end)

  sidebar.open({ mode = "agent" })
  sidebar.send("Inspect note.txt", { role = "agent" })

  vim.wait(1000, function()
    local st = sidebar.get_state()
    return st.active_stream == nil and #st.messages >= 2
  end, 10)

  vim.api.nvim_set_current_dir(orig_cwd)

  local st = sidebar.get_state()
  local lines = vim.api.nvim_buf_get_lines(assert(st.chat_buf, "chat_buf missing"), 0, -1, false)
  local joined = table.concat(lines, "\n")
  expect.equality(joined:match("%*%*Tool call:%*%* `read_file`") ~= nil, true)
  expect.equality(joined:match("%*%*Tool output:%*%* `read_file`") ~= nil, true)
  expect.equality(joined:match("Done inspecting note%.") ~= nil, true)
end

T["cancel stops active agent loop cleanly"] = function()
  local root = make_workspace({ ["x.txt"] = "ok" })
  system_mock.install(function(cmd)
    if cmd[#cmd]:match("/api/ps$") then
      return { code = 0, stdout = '{"models":[]}' }
    end
    return { code = 0, chunks = { '{"message":{"content":"streaming"}}\n' } }
  end)

  local err_called = false
  local handle = agent.run({ prompt = "Long agent run", workspace_root = root }, {
    on_error = function()
      err_called = true
    end,
  })

  expect.equality(handle.is_active(), true)
  handle.cancel()
  expect.equality(handle.is_active(), false)
  vim.wait(50, function()
    return false
  end, 10)
  expect.equality(err_called, false)
end

T["allows re-reading a file after successful edit_buffer_diff without triggering anti-loop"] = function()
  local root = make_workspace({ ["target.lua"] = "local val = 1\n" })
  local tbuf = vim.fn.bufadd(root .. "/target.lua")
  vim.fn.bufload(tbuf)
  vim.api.nvim_set_current_buf(tbuf)

  local turn = 0
  system_mock.install(function(cmd)
    if cmd[#cmd]:match("/api/ps$") then
      return { code = 0, stdout = '{"models":[]}' }
    end
    turn = turn + 1
    if turn == 1 then
      return {
        code = 0,
        chunks = {
          vim.json.encode({
            message = {
              role = "assistant",
              content = "",
              tool_calls = { { ["function"] = { name = "read_file", arguments = { path = "target.lua" } } } },
            },
          }) .. "\n",
          '{"done":true}\n',
        },
      }
    elseif turn == 2 then
      return {
        code = 0,
        chunks = {
          vim.json.encode({
            message = {
              role = "assistant",
              content = "",
              tool_calls = {
                {
                  ["function"] = {
                    name = "edit_buffer_diff",
                    arguments = {
                      path = "target.lua",
                      hunks = { { search = "local val = 1", replace = "local val = 99" } },
                    },
                  },
                },
              },
            },
          }) .. "\n",
          '{"done":true}\n',
        },
      }
    elseif turn == 3 then
      return {
        code = 0,
        chunks = {
          vim.json.encode({
            message = {
              role = "assistant",
              content = "",
              tool_calls = { { ["function"] = { name = "read_file", arguments = { path = "target.lua" } } } },
            },
          }) .. "\n",
          '{"done":true}\n',
        },
      }
    end
    return {
      code = 0,
      chunks = { '{"message":{"content":"Verified val=99"}}\n', '{"done":true}\n' },
    }
  end)

  ---@type table?
  local done_res = nil
  agent.run({
    prompt = "Read, edit, re-read target.lua",
    workspace_root = root,
    on_diff_session = function(session)
      session.accept_all()
    end,
  }, {
    on_done = function(res)
      done_res = res
    end,
  })

  vim.wait(1000, function()
    return done_res ~= nil
  end, 10)
  vim.api.nvim_buf_delete(tbuf, { force = true })
  assert(done_res, "expected agent completion after re-read")
  expect.equality(done_res.reason, "completed")
  expect.equality(done_res.content, "Verified val=99")
  expect.equality(#done_res.tool_history, 3)
end

T["uses Level A decision router when opt-in and falls back to Level B/C on error"] = function()
  local root = make_workspace({ ["main.lua"] = "return true\n" })

  Config.setup({
    preset = "edge_8gb",
    providers = { decision = { enabled = true } },
    models = {
      embed = { enabled = true },
      router = { enabled = true, model = "d1-omni:600m" },
    },
  })

  local seen_tool_names = {}
  system_mock.install(function(cmd, opts)
    local url = cmd[#cmd]
    if url:match("/decide$") then
      return { code = 0, stdout = '{"choice":"agent","labels":["read_file","diagnostics_lsp"]}' }
    elseif url:match("/unload$") then
      return { code = 0, stdout = '{"ok":true}' }
    elseif url:match("/api/ps$") then
      return { code = 0, stdout = '{"models":[]}' }
    elseif url:match("/api/chat$") then
      local body = vim.json.decode(opts.stdin)
      if body.keep_alive == 0 then
        return { code = 0, stdout = '{"done":true}' }
      end
      for _, t in ipairs(body.tools or {}) do
        table.insert(seen_tool_names, t["function"].name)
      end
      return { code = 0, chunks = { '{"message":{"content":"Routed via Level A"}}\n{"done":true}\n' } }
    end
    return { code = 1 }
  end)

  ---@type table?
  local res_a = nil
  agent.run({ prompt = "Check errors in main.lua", workspace_root = root }, {
    on_done = function(r)
      res_a = r
    end,
  })
  vim.wait(500, function()
    return res_a ~= nil
  end, 10)
  assert(res_a, "expected Level A completion")
  expect.equality(seen_tool_names, { "read_file", "diagnostics_lsp" })

  -- Now simulate decision server down -> fallback cleanly to all 6 tools
  seen_tool_names = {}
  system_mock.install(function(cmd, opts)
    local url = cmd[#cmd]
    if url:match("/decide$") then
      return { code = 7, stderr = "connection refused" }
    elseif url:match("/api/ps$") then
      return { code = 0, stdout = '{"models":[]}' }
    elseif url:match("/api/chat$") then
      local body = vim.json.decode(opts.stdin)
      if body.keep_alive == 0 then
        return { code = 0, stdout = '{"done":true}' }
      end
      for _, t in ipairs(body.tools or {}) do
        table.insert(seen_tool_names, t["function"].name)
      end
      return { code = 0, chunks = { '{"message":{"content":"Fallback complete"}}\n{"done":true}\n' } }
    end
    return { code = 1 }
  end)

  ---@type table?
  local res_fb = nil
  agent.run({ prompt = "Check main.lua", workspace_root = root }, {
    on_done = function(r)
      res_fb = r
    end,
  })
  vim.wait(500, function()
    return res_fb ~= nil
  end, 10)
  assert(res_fb, "expected fallback completion")
  expect.equality(#seen_tool_names, 6)
end

T["routes chat mode without tools when decision returns chat and cancels pending decision handle"] = function()
  local root = make_workspace({ ["a.lua"] = "return 1\n" })

  Config.setup({
    preset = "edge_8gb",
    providers = { decision = { enabled = true } },
    models = { router = { enabled = true, model = "d1-omni:600m" } },
  })

  local got_tools = "unset"
  system_mock.install(function(cmd, opts)
    local url = cmd[#cmd]
    if url:match("/decide$") then
      return { code = 0, stdout = '{"choice":"chat"}' }
    elseif url:match("/unload$") then
      return { code = 0, stdout = '{"ok":true}' }
    elseif url:match("/api/ps$") then
      return { code = 0, stdout = '{"models":[]}' }
    elseif url:match("/api/chat$") then
      local body = vim.json.decode(opts.stdin)
      if body.keep_alive == 0 then
        return { code = 0, stdout = '{"done":true}' }
      end
      got_tools = body.tools
      return { code = 0, chunks = { '{"message":{"content":"Chat answer"}}\n{"done":true}\n' } }
    end
    return { code = 1 }
  end)

  ---@type table?
  local done_res = nil
  agent.run({ prompt = "Explain concept", workspace_root = root }, {
    on_done = function(r)
      done_res = r
    end,
  })
  vim.wait(500, function()
    return done_res ~= nil
  end, 10)
  assert(done_res, "expected chat-routed completion")
  expect.equality(got_tools, nil)

  -- Cancelling during pending route_intent_async stops without hitting chat_stream
  local err_called = false
  local handle = agent.run({ prompt = "Abort during decision", workspace_root = root }, {
    on_error = function()
      err_called = true
    end,
  })
  handle.cancel()
  expect.equality(handle.is_active(), false)
  vim.wait(50, function()
    return false
  end, 10)
  expect.equality(err_called, false)
end

return T

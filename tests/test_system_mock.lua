local new_set = MiniTest.new_set
local expect = MiniTest.expect

local system_mock = require("tests.helpers.system_mock")

local T = new_set({
  hooks = {
    post_case = function()
      system_mock.restore()
    end,
  },
})

T["sync wait returns mocked stdout, stderr, and exit code"] = function()
  system_mock.install(function(cmd)
    if cmd[1] == "ollama" then
      return { code = 0, stdout = '{"models":[]}', stderr = "" }
    end
    return { code = 1, stderr = "unknown cmd" }
  end)

  local res = vim.system({ "ollama", "list" }, { text = true }):wait()
  expect.equality(res.code, 0)
  expect.equality(res.stdout, '{"models":[]}')
  expect.equality(#system_mock.calls, 1)
  expect.equality(system_mock.calls[1].cmd, { "ollama", "list" })
end

T["async streaming invokes stdout chunks and on_exit"] = function()
  system_mock.install(function()
    return {
      code = 0,
      chunks = { '{"message":{"content":"hel"}}\n', '{"message":{"content":"lo"}}\n' },
      stdout = '{"done":true}',
    }
  end)

  local received = {}
  local done_code = nil

  vim.system({ "curl", "http://127.0.0.1:11434/api/chat" }, {
    stdout = function(_err, data)
      if data then
        table.insert(received, data)
      end
    end,
  }, function(obj)
    done_code = obj.code
  end)

  vim.wait(500, function()
    return done_code ~= nil and #received == 2
  end, 10)

  expect.equality(done_code, 0)
  expect.equality(received, {
    '{"message":{"content":"hel"}}\n',
    '{"message":{"content":"lo"}}\n',
  })
end

T["kill marks process as killed and returns signal code on exit"] = function()
  system_mock.install(function()
    return { code = 0, stdout = "should not stream" }
  end)

  ---@type { code: integer, signal: integer }?
  local done_obj = nil
  local streamed = false

  local proc = vim.system({ "curl", "stream" }, {
    stdout = function(_err, data)
      if data then
        streamed = true
      end
    end,
  }, function(obj)
    done_obj = obj
  end)

  proc:kill("sigterm")
  expect.equality(proc:is_closing(), true)
  expect.equality(proc.killed_signal, "sigterm")
  expect.equality(proc:wait().code, 143)

  vim.wait(500, function()
    return done_obj ~= nil
  end, 10)

  assert(done_obj, "expected on_exit result object")
  expect.equality(streamed, false)
  expect.equality(done_obj.code, 143)
  expect.equality(done_obj.signal, 15)
end

return T

local new_set = MiniTest.new_set
local expect = MiniTest.expect

local Config = require("chatollama.config")
local providers = require("chatollama.providers")
local decision = require("chatollama.providers.decision")
local system_mock = require("tests.helpers.system_mock")

local T = new_set({
  hooks = {
    pre_case = function()
      providers.reset_state()
      Config.setup({ preset = "edge_8gb" })
    end,
    post_case = function()
      system_mock.restore()
      providers.reset_state()
    end,
  },
})

T["decision adapter handles decide, health, unload, and contract errors"] = function()
  system_mock.install(function(cmd, opts)
    local url = cmd[#cmd]
    if url:match("/decide$") then
      local payload = vim.json.decode(opts.stdin)
      expect.equality(payload.model, "d1-omni:600m")
      return {
        code = 0,
        stdout = vim.json.encode({
          choice = "agent",
          labels = { "read_file", "search_grep" },
          scores = { agent = 0.92, chat = 0.08 },
          latency_ms = 145,
        }),
      }
    elseif url:match("/health$") then
      return { code = 0, stdout = '{"status":"ready"}' }
    elseif url:match("/unload$") then
      return { code = 0, stdout = '{"ok":true}' }
    end
    return { code = 1, stderr = "unexpected endpoint" }
  end)

  ---@type table?
  local dec_res = nil
  decision.decide({ input = "Find bug in loop", choices = { "agent", "chat" } }, function(r)
    dec_res = r
  end)
  vim.wait(500, function()
    return dec_res ~= nil
  end, 10)
  assert(dec_res, "expected decision response")
  expect.equality(dec_res.ok, true)
  expect.equality(dec_res.choice, "agent")
  expect.equality(dec_res.labels, { "read_file", "search_grep" })

  ---@type table?
  local h_res = nil
  decision.health(function(r)
    h_res = r
  end)
  vim.wait(500, function()
    return h_res ~= nil
  end, 10)
  assert(h_res, "expected decision health response")
  expect.equality(h_res.ok, true)
  expect.equality(h_res.status, "ready")

  ---@type table?
  local u_res = nil
  decision.unload("d1-omni:600m", function(r)
    u_res = r
  end)
  vim.wait(500, function()
    return u_res ~= nil
  end, 10)
  assert(u_res, "expected decision unload response")
  expect.equality(u_res.ok, true)

  local err_msg = nil
  decision.chat_stream({}, {
    on_error = function(e)
      err_msg = e
    end,
  })
  assert(err_msg, "expected chat_stream unsupported message")
end

T["providers.decide stays disabled by default and routes when opt-in"] = function()
  ---@type table?
  local disabled_res = nil
  providers.decide({ input = "hello" }, function(r)
    disabled_res = r
  end)
  assert(disabled_res, "expected disabled decision result")
  expect.equality(disabled_res.ok, false)
  expect.equality(disabled_res.fallback, true)

  Config.setup({
    preset = "edge_8gb",
    providers = { decision = { enabled = true } },
    models = { router = { enabled = true, model = "d1-omni:600m" } },
  })

  system_mock.install(function(cmd)
    local url = cmd[#cmd]
    if url:match("/decide$") then
      return { code = 0, stdout = '{"choice":"chat","labels":["read_file"]}' }
    end
    return { code = 0, stdout = '{"models":[]}' }
  end)

  ---@type table?
  local optin_res = nil
  providers.decide({ input = "Explain module" }, function(r)
    optin_res = r
  end)
  vim.wait(500, function()
    return optin_res ~= nil
  end, 10)
  assert(optin_res, "expected enabled decision result")
  expect.equality(optin_res.ok, true)
  expect.equality(optin_res.choice, "chat")
end

T["single_active unloads LFM2.5-embedding with keep_alive=0 before loading LFM3 and emits transition"] = function()
  Config.setup({
    preset = "edge_8gb",
    models = { embed = { enabled = true, model = "lfm2.5-embedding:350m" } },
  })

  local unloaded = {}
  local transitions = {}

  system_mock.install(function(cmd, opts)
    local url = cmd[#cmd]
    if url:match("/api/ps$") then
      return { code = 0, stdout = '{"models":[]}' }
    elseif url:match("/api/embed$") then
      return { code = 0, stdout = '{"model":"lfm2.5-embedding:350m","embeddings":[[1,0]]}' }
    elseif url:match("/api/chat$") then
      local body = vim.json.decode(opts.stdin)
      if body.keep_alive == 0 then
        table.insert(unloaded, body.model)
        return { code = 0, stdout = '{"done":true}' }
      end
      return {
        code = 0,
        chunks = { '{"message":{"content":"ok"}}\n{"done":true,"eval_count":3,"eval_duration":300000000}\n' },
      }
    end
    return { code = 1 }
  end)

  ---@type table?
  local emb_res = nil
  providers.embed({ input = "query" }, function(r)
    emb_res = r
  end)
  vim.wait(500, function()
    return emb_res ~= nil
  end, 10)
  assert(emb_res, "expected embed response")
  expect.equality(emb_res.ok, true)
  expect.equality(providers.state.active_model, "lfm2.5-embedding:350m")

  ---@type table?
  local chat_res = nil
  providers.chat_stream("chat", {
    messages = { { role = "user", content = "hi" } },
  }, {
    on_transition = function(msg)
      table.insert(transitions, msg)
    end,
    on_done = function(r)
      chat_res = r
    end,
  })
  vim.wait(500, function()
    return chat_res ~= nil
  end, 10)
  assert(chat_res, "expected chat_stream response")
  expect.equality(unloaded, { "lfm2.5-embedding:350m" })
  expect.equality(#transitions, 1)
  expect.equality(transitions[1]:match("unloading lfm2%.5%-embedding:350m") ~= nil, true)
  expect.equality(providers.state.active_model, "lfm3:1.7b-q4_K_M")
end

T["single_active unloads router via decision provider and clears state when decision fails"] = function()
  Config.setup({
    preset = "edge_8gb",
    providers = { decision = { enabled = true } },
    models = { router = { enabled = true, model = "d1-omni:600m" } },
  })

  local unloaded_urls = {}
  system_mock.install(function(cmd, opts)
    local url = cmd[#cmd]
    if url:match("/decide$") then
      return { code = 0, stdout = '{"choice":"agent"}' }
    elseif url:match("/unload$") then
      table.insert(unloaded_urls, url)
      return { code = 0, stdout = '{"ok":true}' }
    elseif url:match("/api/ps$") then
      return { code = 0, stdout = '{"models":[]}' }
    elseif url:match("/api/chat$") then
      local body = vim.json.decode(opts.stdin)
      if body.keep_alive == 0 then
        table.insert(unloaded_urls, url)
        return { code = 0, stdout = '{"done":true}' }
      end
      return { code = 0, chunks = { '{"message":{"content":"ok"}}\n{"done":true}\n' } }
    end
    return { code = 1 }
  end)

  local dec_done = false
  providers.decide({ input = "test" }, function()
    dec_done = true
  end)
  vim.wait(500, function()
    return dec_done
  end, 10)

  ---@type table?
  local chat_res = nil
  providers.chat_stream("chat", { messages = { { role = "user", content = "hi" } } }, {
    on_done = function(r)
      chat_res = r
    end,
  })
  vim.wait(500, function()
    return chat_res ~= nil
  end, 10)
  assert(chat_res, "expected chat response after decision")
  expect.equality(unloaded_urls[1]:match(":11435/unload$") ~= nil, true)

  -- Failing decide must not leave router marked as active_model
  providers.reset_state()
  system_mock.install(function()
    return { code = 7, stderr = "refused" }
  end)
  local fail_res = nil
  providers.decide({ input = "fail" }, function(r)
    fail_res = r
  end)
  vim.wait(500, function()
    return fail_res ~= nil
  end, 10)
  assert(fail_res, "expected failed decide response")
  expect.equality(fail_res.ok, false)
  expect.equality(providers.state.active_model, nil)
end

return T

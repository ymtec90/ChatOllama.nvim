local new_set = MiniTest.new_set
local expect = MiniTest.expect

local Config = require("chatollama.config")
local providers = require("chatollama.providers")
local openai_compat = require("chatollama.providers.openai_compat")
local system_mock = require("tests.helpers.system_mock")

local orig_notify

local T = new_set({
  hooks = {
    pre_case = function()
      orig_notify = vim.notify
      providers.reset_state()
      Config.setup({ preset = "edge_8gb" })
    end,
    post_case = function()
      vim.notify = orig_notify
      system_mock.restore()
      providers.reset_state()
    end,
  },
})

T["single_active unloads previous model with keep_alive = 0 when switching"] = function()
  local unloaded = {}
  local streamed = {}

  local fake_provider = {
    unload = function(model, cb)
      table.insert(unloaded, model)
      cb({ ok = true })
    end,
    chat_stream = function(req, cbs)
      table.insert(streamed, req.model)
      cbs.on_done({ content = "ok", tool_calls = {}, metrics = { tokens_per_second = 12 } })
      return {
        cancel = function() end,
        is_active = function()
          return false
        end,
      }
    end,
  }

  local done = false
  providers.ensure_model_policy("embed", "lfm2.5-embedding:350m", Config.options, function()
    providers.ensure_model_policy("chat", "lfm3:1.7b-q4_K_M", Config.options, function()
      done = true
    end, { provider = fake_provider })
  end, { provider = fake_provider })

  expect.equality(done, true)
  expect.equality(unloaded, { "lfm2.5-embedding:350m" })
  expect.equality(providers.state.active_model, "lfm3:1.7b-q4_K_M")

  -- Same model avoids redundant unload
  providers.ensure_model_policy(
    "edit",
    "lfm3:1.7b-q4_K_M",
    Config.options,
    function() end,
    { provider = fake_provider }
  )
  expect.equality(unloaded, { "lfm2.5-embedding:350m" })
  expect.equality(streamed, {})
end

T["coexist_embed keeps embed model loaded when switching to chat"] = function()
  Config.setup({ preset = "balanced_16gb" })
  local unloaded = {}
  local fake_provider = {
    unload = function(model, cb)
      table.insert(unloaded, model)
      cb({ ok = true })
    end,
  }

  providers.ensure_model_policy("embed", "lfm2.5-embedding:350m", Config.options, function() end, {
    provider = fake_provider,
  })
  providers.ensure_model_policy("chat", "lfm3:1.7b-q4_K_M", Config.options, function() end, {
    provider = fake_provider,
  })

  expect.equality(unloaded, {})
  expect.equality(providers.state.resident_by_group.embed, "lfm2.5-embedding:350m")
  expect.equality(providers.state.resident_by_group.gen, "lfm3:1.7b-q4_K_M")
end

T["check_ram_budget warns when model exceeds ram_budget_mb"] = function()
  local ok_res = providers.check_ram_budget(1200, Config.options)
  expect.equality(ok_res.ok, true)

  local over_res = providers.check_ram_budget(4700, Config.options)
  expect.equality(over_res.ok, false)
  assert(over_res.warning, "expected ram budget warning")
  expect.equality(over_res.warning:match("2200 MB") ~= nil, true)
end

T["detect_fallback_level resolves levels A, B, and C"] = function()
  local installed = {
    { name = "lfm3:1.7b-q4_K_M" },
    { name = "lfm2.5-embedding:350m" },
    { name = "d1-omni:600m" },
  }

  -- Level C: default edge_8gb (embed & router disabled)
  expect.equality(providers.detect_fallback_level(Config.options, installed), "C")

  -- Level B: embed enabled, router disabled
  local cfg_b = Config.setup({
    models = { embed = { enabled = true } },
  })
  expect.equality(providers.detect_fallback_level(cfg_b, installed), "B")

  -- Level A: embed + router + decision provider enabled
  local cfg_a = Config.setup({
    models = {
      embed = { enabled = true },
      router = { enabled = true },
    },
    providers = {
      decision = { enabled = true },
    },
  })
  expect.equality(providers.detect_fallback_level(cfg_a, installed), "A")

  -- Graceful degradation back to C if embed/router models missing locally
  expect.equality(providers.detect_fallback_level(cfg_a, { { name = "lfm3:1.7b-q4_K_M" } }), "C")
end

T["openai_compat streams SSE chunks until [DONE]"] = function()
  system_mock.install(function()
    return {
      code = 0,
      chunks = {
        'data: {"choices":[{"delta":{"content":"Hi "}}]}\n\n',
        'data: {"choices":[{"delta":{"content":"edge"}}]}\n\n',
        "data: [DONE]\n\n",
      },
    }
  end)

  ---@type table?
  local done_res = nil
  openai_compat.chat_stream({
    model = "lfm3:1.7b",
    messages = { { role = "user", content = "hi" } },
  }, {
    on_done = function(res)
      done_res = res
    end,
  })

  vim.wait(500, function()
    return done_res ~= nil
  end, 10)
  assert(done_res, "expected done_res")
  expect.equality(done_res.content, "Hi edge")
end

T["chat_stream checks /api/ps and unloads pre-existing resident model in single_active"] = function()
  local unloaded_models = {}
  system_mock.install(function(cmd, opts)
    local url = cmd[#cmd]
    if url:match("/api/ps$") then
      return {
        code = 0,
        stdout = '{"models":[{"name":"qwen2.5-coder:7b","size":4800000000}]}',
      }
    elseif url:match("/api/chat$") then
      local body = vim.json.decode(opts.stdin)
      if body.keep_alive == 0 then
        table.insert(unloaded_models, body.model)
        return { code = 0, stdout = '{"done":true}' }
      end
      return {
        code = 0,
        chunks = { '{"message":{"content":"ready"}}\n{"done":true,"eval_count":5,"eval_duration":500000000}\n' },
      }
    end
    return { code = 1, stderr = "unexpected" }
  end)

  ---@type table?
  local done_res = nil
  providers.chat_stream("chat", {
    messages = { { role = "user", content = "hi" } },
  }, {
    on_done = function(res)
      done_res = res
    end,
  })

  vim.wait(500, function()
    return done_res ~= nil
  end, 10)
  assert(done_res, "expected done_res")
  expect.equality(unloaded_models, { "qwen2.5-coder:7b" })
  expect.equality(done_res.content, "ready")
  expect.equality(providers.state.active_model, "lfm3:1.7b-q4_K_M")
end

T["ensure_model_policy surfaces unload error and warns when unload fails"] = function()
  local warnings = {}
  ---@diagnostic disable-next-line: duplicate-set-field
  vim.notify = function(msg, level)
    table.insert(warnings, { msg = msg, level = level })
  end

  local failing_provider = {
    unload = function(_model, cb)
      cb({ ok = false, error = "timeout" })
    end,
  }

  local got_err = nil
  providers.state.active_model = "old-model:1b"
  providers.ensure_model_policy("chat", "lfm3:1.7b-q4_K_M", Config.options, function(err)
    got_err = err
  end, { provider = failing_provider })

  assert(got_err, "expected unload error")
  expect.equality(got_err:match("timeout") ~= nil, true)
  expect.equality(#warnings, 1)
  expect.equality(warnings[1].level, vim.log.levels.WARN)
  expect.equality(warnings[1].msg:match("old%-model:1b") ~= nil, true)
end

T["embed clears active_model state on failure and unload_all unloads multi-provider models"] = function()
  Config.setup({
    preset = "balanced_16gb",
    providers = { decision = { enabled = true } },
    models = {
      embed = { enabled = true, model = "lfm2.5-embedding:350m" },
      router = { enabled = true, model = "d1-omni:600m" },
    },
  })

  local unloaded = {}
  system_mock.install(function(cmd, opts)
    local url = cmd[#cmd]
    if url:match("/api/embed$") then
      return { code = 7, stderr = "connection refused" }
    elseif url:match("/unload$") or url:match("/api/chat$") then
      local body = opts.stdin and vim.json.decode(opts.stdin) or {}
      table.insert(unloaded, { url = url, model = body.model })
      return { code = 0, stdout = '{"done":true}' }
    end
    return { code = 0, stdout = '{"models":[]}' }
  end)

  local emb_res = nil
  providers.embed({ input = "hello" }, function(res)
    emb_res = res
  end)

  vim.wait(500, function()
    return emb_res ~= nil
  end, 10)

  assert(emb_res, "expected embed result")
  expect.equality(emb_res.ok, false)
  expect.equality(providers.state.active_model, nil)
  expect.equality(providers.state.resident_by_group.embed, nil)

  providers.state.active_model = "lfm3:1.7b-q4_K_M"
  providers.state.active_provider = "ollama"
  providers.state.resident_by_group = {
    gen = "lfm3:1.7b-q4_K_M",
    router = "d1-omni:600m",
  }
  providers.state.resident_provider_by_group = {
    gen = "ollama",
    router = "decision",
  }

  local done = false
  providers.unload_all(function()
    done = true
  end)

  vim.wait(500, function()
    return done
  end, 10)

  expect.equality(done, true)
  expect.equality(providers.state.active_model, nil)
  expect.equality(providers.state.resident_by_group, {})
  expect.equality(#unloaded, 2)
end

return T

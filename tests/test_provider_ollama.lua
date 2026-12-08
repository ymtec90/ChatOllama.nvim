local new_set = MiniTest.new_set
local expect = MiniTest.expect

local Config = require("chatollama.config")
local ollama = require("chatollama.providers.ollama")
local system_mock = require("tests.helpers.system_mock")

local T = new_set({
  hooks = {
    pre_case = function()
      Config.setup({ preset = "edge_8gb" })
    end,
    post_case = function()
      system_mock.restore()
    end,
  },
})

T["chat_stream buffers fragmented NDJSON, extracts tool_calls and metrics"] = function()
  system_mock.install(function()
    return {
      code = 0,
      chunks = {
        '{"message":{"role":"assistant","content":"Hel',
        'lo "}}\n{"message":{"role":"assistant","content":"Neovim","tool_calls":[{"function":{"name":"read_file","arguments":{"path":"README.md"}}}]}}\n',
        '{"done":true,"eval_count":20,"eval_duration":2000000000,"prompt_eval_count":50,"prompt_eval_duration":500000000,"total_duration":2500000000}\n',
      },
    }
  end)

  local chunks = {}
  ---@type table?
  local done_res = nil
  local err_res = nil

  ollama.chat_stream({
    model = "lfm3:1.7b-q4_K_M",
    messages = { { role = "user", content = "hi" } },
    num_thread = 2,
    num_batch = 64,
    num_ctx = 4096,
    max_output_tokens = 768,
    keep_alive = "45s",
  }, {
    on_chunk = function(c)
      table.insert(chunks, c)
    end,
    on_done = function(res)
      done_res = res
    end,
    on_error = function(err)
      err_res = err
    end,
  })

  vim.wait(500, function()
    return done_res ~= nil
  end, 10)

  assert(done_res, "expected done_res")
  expect.equality(err_res, nil)
  expect.equality(#chunks, 2)
  expect.equality(done_res.content, "Hello Neovim")
  expect.equality(#done_res.tool_calls, 1)
  expect.equality(done_res.tool_calls[1]["function"].name, "read_file")
  expect.equality(done_res.metrics.eval_count, 20)
  expect.equality(done_res.metrics.tokens_per_second, 10.0)

  local sent_payload = vim.json.decode(system_mock.calls[1].opts.stdin)
  expect.equality(sent_payload.options.num_thread, 2)
  expect.equality(sent_payload.options.num_batch, 64)
  expect.equality(sent_payload.options.num_ctx, 4096)
  expect.equality(sent_payload.options.num_predict, 768)
  expect.equality(sent_payload.keep_alive, "45s")
end

T["chat_stream cancel sends sigterm and suppresses on_error"] = function()
  system_mock.install(function()
    return {
      code = 0,
      chunks = { '{"message":{"content":"partial"}}\n' },
    }
  end)

  local err_called = false
  local handle = ollama.chat_stream({
    model = "lfm3:1.7b-q4_K_M",
    messages = { { role = "user", content = "hi" } },
  }, {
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

T["chat_stream propagates Ollama JSON error"] = function()
  system_mock.install(function()
    return {
      code = 0,
      chunks = { '{"error":"model \'missing\' not found"}\n' },
    }
  end)

  local got_err = nil
  ollama.chat_stream({
    model = "missing",
    messages = { { role = "user", content = "hi" } },
  }, {
    on_error = function(err)
      got_err = err
    end,
  })

  vim.wait(500, function()
    return got_err ~= nil
  end, 10)
  expect.equality(got_err, "model 'missing' not found")
end

T["embed, list_models, ps, show_model, unload, and decide work cleanly"] = function()
  system_mock.install(function(cmd)
    local url = cmd[#cmd]
    if url:match("/api/embed$") then
      return { code = 0, stdout = '{"model":"lfm2.5-embedding:350m","embeddings":[[0.1,0.2]]}' }
    elseif url:match("/api/tags$") then
      return {
        code = 0,
        stdout = '{"models":[{"name":"lfm3:1.7b-q4_K_M","size":1153433600,"details":{"family":"lfm3","quantization_level":"Q4_K_M","parameter_size":"1.7B"}}]}',
      }
    elseif url:match("/api/ps$") then
      return {
        code = 0,
        stdout = '{"models":[{"name":"lfm3:1.7b-q4_K_M","size":1258291200,"size_vram":0,"expires_at":"2026-12-08T18:30:00Z"}]}',
      }
    elseif url:match("/api/show$") then
      return {
        code = 0,
        stdout = '{"details":{"family":"lfm3","quantization_level":"Q4_K_M","parameter_size":"1.7B"},"model_info":{"lfm3.context_length":32768}}',
      }
    elseif url:match("/api/chat$") then
      return { code = 0, stdout = '{"done":true}' }
    end
    return { code = 1, stderr = "unexpected url" }
  end)

  ---@type table?
  local embed_res = nil
  ollama.embed({ model = "lfm2.5-embedding:350m", input = "hello" }, function(r)
    embed_res = r
  end)
  vim.wait(500, function()
    return embed_res ~= nil
  end, 10)
  assert(embed_res, "expected embed_res")
  expect.equality(embed_res.ok, true)
  expect.equality(embed_res.embeddings, { { 0.1, 0.2 } })

  local tags = ollama.list_models_sync()
  expect.equality(tags.ok, true)
  expect.equality(tags.models[1].name, "lfm3:1.7b-q4_K_M")
  expect.equality(tags.models[1].size_mb, 1100.0)

  local ps = ollama.ps_sync()
  expect.equality(ps.ok, true)
  expect.equality(ps.models[1].size_mb, 1200.0)

  ---@type table?
  local show_res = nil
  ollama.show_model("lfm3:1.7b-q4_K_M", function(r)
    show_res = r
  end)
  vim.wait(500, function()
    return show_res ~= nil
  end, 10)
  assert(show_res, "expected show_res")
  expect.equality(show_res.ok, true)
  expect.equality(show_res.info.context_length, 32768)

  ---@type table?
  local unload_res = nil
  ollama.unload("lfm3:1.7b-q4_K_M", function(r)
    unload_res = r
  end)
  vim.wait(500, function()
    return unload_res ~= nil
  end, 10)
  assert(unload_res, "expected unload_res")
  expect.equality(unload_res.ok, true)
  local last_stdin = system_mock.calls[#system_mock.calls].opts.stdin
  expect.equality(last_stdin:match('"keep_alive":0') ~= nil, true)
  expect.equality(last_stdin:match('"messages":%[%]') ~= nil, true)

  local decide_res = nil
  ollama.decide({ input = "x" }, function(r)
    decide_res = r
  end)
  assert(decide_res, "expected decide_res")
  expect.equality(decide_res.ok, false)
end

return T

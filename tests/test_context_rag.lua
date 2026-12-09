local new_set = MiniTest.new_set
local expect = MiniTest.expect

local Config = require("chatollama.config")
local rag = require("chatollama.context.rag")
local providers = require("chatollama.providers")
local system_mock = require("tests.helpers.system_mock")

local tmp_dirs = {}

local function make_workspace(files)
  local root = vim.fn.tempname()
  vim.fn.mkdir(root, "p")
  table.insert(tmp_dirs, root)
  for rel, content in pairs(files or {}) do
    local full = root .. "/" .. rel
    vim.fn.mkdir(vim.fn.fnamemodify(full, ":h"), "p")
    local fd = assert(io.open(full, "w"), "unable to write temp workspace file")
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
      rag.clear()
    end,
    post_case = function()
      system_mock.restore()
      providers.reset_state()
      rag.clear()
      for _, d in ipairs(tmp_dirs) do
        vim.fn.delete(d, "rf")
      end
      tmp_dirs = {}
    end,
  },
})

T["chunk_lines and cosine_similarity compute valid slices and scores"] = function()
  local lines = {}
  for i = 1, 50 do
    table.insert(lines, "line " .. i)
  end
  local chunks = rag.chunk_lines(lines, { file = "a.lua", chunk_size = 40, overlap = 5 })
  expect.equality(#chunks, 2)
  expect.equality(chunks[1].start_line, 1)
  expect.equality(chunks[1].end_line, 40)
  expect.equality(chunks[2].start_line, 36)
  expect.equality(chunks[2].end_line, 50)

  expect.equality(math.abs(rag.cosine_similarity({ 1, 0 }, { 1, 0 }) - 1) < 1e-6, true)
  expect.equality(rag.cosine_similarity({ 1, 0 }, { 0, 1 }), 0)
  expect.equality(rag.cosine_similarity({}, { 1 }), 0)
end

T["on-demand rag.search ranks semantic match via LFM2.5-embedding and unloads embed on next chat"] = function()
  local root = make_workspace({
    ["auth.lua"] = "local function verify_token(tok)\n  return tok ~= ''\nend\n",
    ["math.lua"] = "local function add(a, b)\n  return a + b\nend\n",
  })

  Config.setup({
    preset = "edge_8gb",
    models = { embed = { enabled = true, model = "lfm2.5-embedding:350m" } },
  })

  local unloaded = {}
  system_mock.install(function(cmd, opts)
    local url = cmd[#cmd]
    if url:match("/api/ps$") then
      return { code = 0, stdout = '{"models":[]}' }
    elseif url:match("/api/embed$") then
      local payload = vim.json.decode(opts.stdin)
      if type(payload.input) == "table" then
        local vecs = {}
        for _, chunk_text in ipairs(payload.input) do
          if chunk_text:match("verify_token") then
            table.insert(vecs, { 1, 0 })
          else
            table.insert(vecs, { 0, 1 })
          end
        end
        return { code = 0, stdout = vim.json.encode({ model = payload.model, embeddings = vecs }) }
      end
      -- Query embedding points toward auth.lua
      return { code = 0, stdout = vim.json.encode({ model = payload.model, embeddings = { { 1, 0 } } }) }
    elseif url:match("/api/chat$") then
      local body = vim.json.decode(opts.stdin)
      if body.keep_alive == 0 then
        table.insert(unloaded, body.model)
        return { code = 0, stdout = '{"done":true}' }
      end
      return { code = 0, chunks = { '{"message":{"content":"used verify_token"}}\n{"done":true}\n' } }
    end
    return { code = 1 }
  end)

  ---@type table?
  local search_res = nil
  rag.search("authentication token", {
    workspace_root = root,
    paths = { "auth.lua", "math.lua" },
    top_k = 2,
  }, function(r)
    search_res = r
  end)

  vim.wait(500, function()
    return search_res ~= nil
  end, 10)
  assert(search_res, "expected RAG search result")
  expect.equality(search_res.ok, true)
  expect.equality(search_res.level, "B")
  expect.equality(search_res.fallback, false)
  expect.equality(search_res.results[1].file, "auth.lua")
  expect.equality(rag.stats(root).files, 2)

  -- Switching to chat under single_active must unload lfm2.5-embedding:350m with keep_alive = 0
  ---@type table?
  local chat_res = nil
  providers.chat_stream("chat", { messages = { { role = "user", content = "summarize" } } }, {
    on_done = function(r)
      chat_res = r
    end,
  })
  vim.wait(500, function()
    return chat_res ~= nil
  end, 10)
  assert(chat_res, "expected chat response after RAG")
  expect.equality(unloaded, { "lfm2.5-embedding:350m" })
end

T["rag.search degrades gracefully to Level C grep when embed is disabled or fails"] = function()
  local root = make_workspace({ ["sample.lua"] = "local target = 7\n" })

  system_mock.install(function(cmd)
    if cmd[1] == "rg" or cmd[1] == "grep" then
      return { code = 0, stdout = "sample.lua:1:1:local target = 7\n" }
    end
    return { code = 1, stderr = "embed daemon offline" }
  end)

  -- 1. Disabled in edge_8gb preset -> Level C fallback
  ---@type table?
  local res_disabled = nil
  rag.search("target", { workspace_root = root, use_rg = true }, function(r)
    res_disabled = r
  end)
  vim.wait(500, function()
    return res_disabled ~= nil
  end, 10)
  assert(res_disabled, "expected Level C result when disabled")
  expect.equality(res_disabled.level, "C")
  expect.equality(res_disabled.fallback, true)
  expect.equality(res_disabled.content:match("sample.lua:1:1") ~= nil, true)

  -- 2. Enabled but /api/embed fails -> transparent fallback to Level C
  Config.setup({
    preset = "edge_8gb",
    models = { embed = { enabled = true, model = "lfm2.5-embedding:350m" } },
  })
  ---@type table?
  local res_err = nil
  rag.search("target", { workspace_root = root, paths = { "sample.lua" }, use_rg = true }, function(r)
    res_err = r
  end)
  vim.wait(500, function()
    return res_err ~= nil
  end, 10)
  assert(res_err, "expected Level C fallback on embed error")
  expect.equality(res_err.level, "C")
  expect.equality(res_err.fallback, true)
  expect.equality(res_err.content:match("sample.lua:1:1") ~= nil, true)
end

T["index_files refreshes last_used on cache hit for true LRU eviction"] = function()
  local lines = {}
  for i = 1, 1600 do
    table.insert(lines, "line " .. i)
  end
  local big_text = table.concat(lines, "\n")
  local root = make_workspace({
    ["f1.lua"] = big_text,
    ["f2.lua"] = big_text,
    ["f3.lua"] = big_text,
    ["f4.lua"] = big_text,
    ["f5.lua"] = big_text,
  })

  Config.setup({
    preset = "edge_8gb",
    models = { embed = { enabled = true, model = "lfm2.5-embedding:350m" } },
  })

  local embed_calls = 0
  system_mock.install(function(cmd, opts)
    local url = cmd[#cmd]
    if url:match("/api/ps$") then
      return { code = 0, stdout = '{"models":[]}' }
    elseif url:match("/api/embed$") then
      embed_calls = embed_calls + 1
      local body = vim.json.decode(opts.stdin)
      local out = {}
      for _ in ipairs(body.input or {}) do
        table.insert(out, { 1, 0 })
      end
      return { code = 0, stdout = vim.json.encode({ embeddings = out }) }
    end
    return { code = 1 }
  end)

  local function index_sync(path)
    local res = nil
    rag.index_files({ path }, { workspace_root = root }, function(r)
      res = r
    end)
    vim.wait(500, function()
      return res ~= nil
    end, 10)
    return res
  end

  index_sync("f1.lua")
  index_sync("f2.lua")
  index_sync("f3.lua")
  index_sync("f4.lua")
  local before_hit = embed_calls
  -- Cache hit on f1.lua must refresh f1's recency
  index_sync("f1.lua")
  expect.equality(embed_calls, before_hit)

  -- Adding f5.lua pushes chunks > 200 and evicts f2.lua (oldest unused), keeping f1.lua
  index_sync("f5.lua")
  local after_f5 = embed_calls
  index_sync("f1.lua")
  expect.equality(embed_calls, after_f5)

  index_sync("f2.lua")
  expect.equality(embed_calls, after_f5 + 1)
end

T["build_context_blocks_async cancel suppresses pending callback"] = function()
  local root = make_workspace({ ["a.lua"] = "local alpha = 1\n" })
  local context = require("chatollama.context")
  Config.setup({
    preset = "edge_8gb",
    models = { embed = { enabled = true, model = "lfm2.5-embedding:350m" } },
  })

  system_mock.install(function(cmd)
    if cmd[#cmd]:match("/api/ps$") then
      return { code = 0, stdout = '{"models":[]}' }
    end
    return { code = 0, delay_ms = 80, stdout = '{"embeddings":[[1,0]]}' }
  end)

  local called = false
  local handle = context.build_context_blocks_async("Find @search:alpha", { workspace_root = root }, function()
    called = true
  end)
  handle.cancel()

  vim.wait(150, function()
    return called
  end, 10)
  expect.equality(called, false)
end

return T

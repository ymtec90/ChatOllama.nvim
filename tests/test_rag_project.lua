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

T["scan_project_files skips ignored directories and enforces preset cap"] = function()
  local files = {
    ["src/app.lua"] = "return true\n",
    ["README.md"] = "# Docs\n",
    ["node_modules/pkg/index.js"] = "module.exports = {}\n",
    ["__pycache__/mod.py"] = "x = 1\n",
    [".git/config"] = "[core]\n",
    ["dist/bundle.js"] = "var a = 1;\n",
    ["image.png"] = "binary",
  }
  for i = 1, 30 do
    files[string.format("src/mod_%02d.lua", i)] = "return " .. i .. "\n"
  end

  local root = make_workspace(files)
  local scanned = rag.scan_project_files(root)

  expect.equality(#scanned <= 25, true)
  for _, p in ipairs(scanned) do
    expect.equality(p:match("node_modules") == nil, true)
    expect.equality(p:match("__pycache__") == nil, true)
    expect.equality(p:match("%.git/") == nil, true)
    expect.equality(p:match("/dist/") == nil, true)
    expect.equality(p:match("%.png$") == nil, true)
  end
end

T["index_project gracefully falls back to Level C when embed is disabled"] = function()
  local root = make_workspace({ ["main.lua"] = "print('hi')\n" })
  Config.setup({ preset = "edge_8gb" }) -- embed disabled by default

  local result = nil
  rag.index_project({ workspace_root = root }, function(res)
    result = res
  end)

  expect.no_equality(result, nil)
  expect.equality(result.ok, false)
  expect.equality(result.fallback, true)
  expect.equality(result.level, "C")
end

T["index_project batches embeddings asynchronously and supports cancellation"] = function()
  local files = {}
  for i = 1, 5 do
    files[string.format("m%d.lua", i)] = string.format("local function fn_%d()\n  return %d\nend\n", i, i)
  end
  local root = make_workspace(files)

  Config.setup({
    preset = "edge_8gb",
    models = { embed = { enabled = true, model = "lfm2.5-embedding:350m" } },
    agent = { rag = { batch_size = 2 } },
  })

  local embed_calls = 0
  local progress_events = {}
  system_mock.install(function(cmd, opts)
    local url = cmd[#cmd]
    if url:match("/api/ps$") then
      return { code = 0, stdout = '{"models":[]}' }
    elseif url:match("/api/embed$") then
      embed_calls = embed_calls + 1
      local payload = vim.json.decode(opts.stdin)
      local vecs = {}
      for _ in ipairs(payload.input) do
        table.insert(vecs, { 1, 0 })
      end
      return { code = 0, stdout = vim.json.encode({ model = payload.model, embeddings = vecs }) }
    end
    return { code = 1 }
  end)

  local done_res = nil
  rag.index_project({
    workspace_root = root,
    batch_size = 2,
    on_progress = function(done, total)
      table.insert(progress_events, { done = done, total = total })
    end,
  }, function(res)
    done_res = res
  end)

  vim.wait(500, function()
    return done_res ~= nil
  end, 10)

  expect.equality(done_res.ok, true)
  expect.equality(done_res.indexed_files, 5)
  expect.equality(done_res.total_chunks, 5)
  expect.equality(embed_calls, 3)
  expect.equality(#progress_events, 3)

  -- Cancel immediately prevents completion callback
  rag.clear(root)
  local cancelled_cb = false
  local handle = rag.index_project({ workspace_root = root, batch_size = 2 }, function()
    cancelled_cb = true
  end)
  handle.cancel()
  vim.wait(50)
  expect.equality(cancelled_cb, false)
end

return T

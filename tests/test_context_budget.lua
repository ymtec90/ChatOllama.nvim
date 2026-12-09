local new_set = MiniTest.new_set
local expect = MiniTest.expect

local Config = require("chatollama.config")
local context = require("chatollama.context")
local budget = require("chatollama.context.budget")
local system_mock = require("tests.helpers.system_mock")

local tmp_dirs = {}
local created_bufs = {}

local function make_workspace(files)
  local root = vim.fn.tempname()
  vim.fn.mkdir(root, "p")
  table.insert(tmp_dirs, root)
  for rel, content in pairs(files or {}) do
    local full = root .. "/" .. rel
    vim.fn.mkdir(vim.fn.fnamemodify(full, ":h"), "p")
    local fd = assert(io.open(full, "w"), "unable to open temp file")
    fd:write(content)
    fd:close()
  end
  return root
end

local T = new_set({
  hooks = {
    pre_case = function()
      Config.setup({ preset = "edge_8gb" })
      context.clear()
    end,
    post_case = function()
      system_mock.restore()
      context.clear()
      for _, b in ipairs(created_bufs) do
        if vim.api.nvim_buf_is_valid(b) then
          vim.api.nvim_buf_delete(b, { force = true })
        end
      end
      created_bufs = {}
      for _, d in ipairs(tmp_dirs) do
        vim.fn.delete(d, "rf")
      end
      tmp_dirs = {}
    end,
  },
})

T["budget.allocate follows PRD edge_8gb proportions"] = function()
  local alloc = budget.allocate(4096, 768)
  expect.equality(alloc.num_ctx, 4096)
  expect.equality(alloc.output, 768)
  expect.equality(alloc.system, 819)
  expect.equality(alloc.context, 1638)
  expect.equality(alloc.history, 871)
end

T["budget.truncate_head_tail preserves head and tail within max_bytes"] = function()
  local text = string.rep("H", 200) .. string.rep("M", 500) .. string.rep("T", 200)
  local clipped, truncated = budget.truncate_head_tail(text, 250)
  expect.equality(truncated, true)
  expect.equality(#clipped <= 250, true)
  expect.equality(vim.startswith(clipped, "HHHH"), true)
  expect.equality(clipped:sub(-4), "TTTT")
end

T["budget.pack trims context and keeps sliding-window recent history"] = function()
  local huge_ctx = string.rep("A", 12000)
  local old_turn = { role = "user", content = string.rep("O", 2500) }
  local mid_turn = { role = "assistant", content = string.rep("M", 2500) }
  local latest_turn = { role = "user", content = "recent question" }

  local packed = budget.pack({
    num_ctx = 4096,
    max_output_tokens = 768,
    system = "You are a concise edge assistant.",
    context_blocks = {
      { label = "@file:big.lua", content = huge_ctx },
    },
    history = { old_turn, mid_turn, latest_turn },
  })

  expect.equality(packed.stats.truncated_blocks >= 1, true)
  expect.equality(packed.stats.dropped_history >= 1, true)
  expect.equality(packed.stats.total_tokens <= 4096, true)

  local last_msg = packed.messages[#packed.messages]
  expect.equality(last_msg.role, "user")
  expect.equality(last_msg.content:match("recent question") ~= nil, true)
end

T["context.resolve_refs expands @file, @buffer, @diagnostics, and @search safely"] = function()
  local root = make_workspace({
    ["src/app.lua"] = "local target_symbol = 42\nreturn target_symbol\n",
  })

  local bufnr = vim.api.nvim_create_buf(true, false)
  table.insert(created_bufs, bufnr)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { "local current_buf_line = true" })

  local ns = vim.api.nvim_create_namespace("TestContextBudgetDiag")
  vim.diagnostic.set(ns, bufnr, {
    { lnum = 0, col = 0, severity = vim.diagnostic.severity.ERROR, message = "sample diagnostic error" },
  })

  system_mock.install(function(cmd)
    if cmd[1] == "rg" or cmd[1] == "grep" then
      return { code = 0, stdout = "src/app.lua:1:1:local target_symbol = 42\n" }
    end
    return { code = 1 }
  end)

  local prompt = "Check @file:src/app.lua @file:../etc/passwd @buffer @diagnostics @search:target_symbol"
  local expanded = context.resolve_refs(prompt, { bufnr = bufnr, workspace_root = root })
  assert(expanded, "expected expanded context string")

  expect.equality(expanded:match("local target_symbol = 42") ~= nil, true)
  expect.equality(expanded:match("escapes workspace root") ~= nil, true)
  expect.equality(expanded:match("current_buf_line") ~= nil, true)
  expect.equality(expanded:match("sample diagnostic error") ~= nil, true)
  expect.equality(expanded:match("src/app.lua:1:1") ~= nil, true)
end

T["budget.pack breaks chronologically without leaking older turns and preserves oversized latest prompt"] = function()
  local old_small = { role = "user", content = "old small turn" }
  local mid_large = { role = "assistant", content = string.rep("M", 5000) }
  local newest = { role = "user", content = "newest prompt" }

  local packed = budget.pack({
    num_ctx = 4096,
    max_output_tokens = 768,
    system = "sys",
    history = { old_small, mid_large, newest },
  })

  expect.equality(packed.stats.dropped_history, 2)
  local joined = vim.json.encode(packed.messages)
  expect.equality(joined:match("old small turn") == nil, true)
  expect.equality(joined:match("newest prompt") ~= nil, true)

  -- Oversized latest prompt alone in history must still be kept (truncated) rather than dropped
  local huge_prompt = { role = "user", content = string.rep("P", 15000) }
  local packed_huge = budget.pack({
    num_ctx = 4096,
    max_output_tokens = 768,
    history = { huge_prompt },
  })
  local last = packed_huge.messages[#packed_huge.messages]
  assert(last, "expected fallback truncated user message")
  expect.equality(last.role, "user")
  expect.equality(packed_huge.stats.total_tokens <= 4096, true)
end

T["build_context_blocks_async resolves @search asynchronously in Level C without blocking"] = function()
  local root = make_workspace({ ["file.lua"] = "local alpha = 1\nlocal beta = 2\n" })
  system_mock.install(function(cmd)
    if cmd[1] == "rg" or cmd[1] == "grep" then
      return { code = 0, stdout = "file.lua:1:1:local alpha = 1\n" }
    end
    return { code = 1 }
  end)

  ---@type table[]?
  local blocks = nil
  context.build_context_blocks_async("Check @search:alpha and @search:beta", { workspace_root = root }, function(res)
    blocks = res
  end)

  vim.wait(500, function()
    return blocks ~= nil
  end, 10)
  assert(blocks, "expected async context blocks")
  expect.equality(#blocks, 2)
  expect.equality(blocks[1].label, "@search:alpha")
  expect.equality(blocks[2].label, "@search:beta")
end

return T

local new_set = MiniTest.new_set
local expect = MiniTest.expect

local Config = require("chatollama.config")
local basket = require("chatollama.context.basket")
local context = require("chatollama.context")
local ui_basket = require("chatollama.ui.basket")

local tmp_dirs = {}
local created_bufs = {}
local orig_notify

local function make_workspace(files)
  local root = vim.fn.tempname()
  vim.fn.mkdir(root, "p")
  table.insert(tmp_dirs, root)
  for rel, content in pairs(files or {}) do
    local full = root .. "/" .. rel
    vim.fn.mkdir(vim.fn.fnamemodify(full, ":h"), "p")
    local fd = assert(io.open(full, "wb"), "unable to write temp file")
    fd:write(content)
    fd:close()
  end
  return root
end

local T = new_set({
  hooks = {
    pre_case = function()
      orig_notify = vim.notify
      ---@diagnostic disable-next-line: duplicate-set-field
      vim.notify = function() end
      Config.setup({ preset = "edge_8gb" })
      basket.clear({ all = true })
    end,
    post_case = function()
      vim.notify = orig_notify
      ui_basket.close()
      basket.clear({ all = true })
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

T["add, deduplicate, and enforce workspace safety and max_files"] = function()
  local root = make_workspace({
    ["a.lua"] = "local a = 1\n",
    ["b.lua"] = "local b = 2\n",
  })
  local outside = make_workspace({
    ["secret.txt"] = "top secret\n",
  })

  local ok_a, item_a = basket.add("a.lua", { workspace_root = root })
  expect.equality(ok_a, true)
  expect.equality(item_a.rel_path, "a.lua")

  local ok_dup, err_dup = basket.add("a.lua", { workspace_root = root })
  expect.equality(ok_dup, false)
  expect.equality(tostring(err_dup):match("Already in basket") ~= nil, true)

  local ok_escape, err_escape = basket.add(outside .. "/secret.txt", { workspace_root = root })
  expect.equality(ok_escape, false)
  expect.equality(tostring(err_escape):match("escapes workspace root") ~= nil, true)

  local symlink_path = root .. "/link_secret.txt"
  local link_ok = pcall(vim.uv.fs_symlink, outside .. "/secret.txt", symlink_path)
  if link_ok then
    local ok_sym, err_sym = basket.add("link_secret.txt", { workspace_root = root })
    expect.equality(ok_sym, false)
    expect.equality(tostring(err_sym):match("outside workspace root") ~= nil, true)
  end

  Config.setup({ preset = "edge_8gb", basket = { max_files = 2 } })
  local ok_b = basket.add("b.lua", { workspace_root = root })
  expect.equality(ok_b, true)

  local extra_file = root .. "/c.lua"
  local fd = assert(io.open(extra_file, "w"))
  fd:write("local c = 3\n")
  fd:close()
  local ok_c, err_c = basket.add("c.lua", { workspace_root = root })
  expect.equality(ok_c, false)
  expect.equality(tostring(err_c):match("Basket limit reached") ~= nil, true)
end

T["get_file_stats detects binaries and budget_summary flags over_budget"] = function()
  local big_text = string.rep("local line = 'hello world'\n", 400)
  local root = make_workspace({
    ["big.lua"] = big_text,
    ["blob.bin"] = "PNG\0\1\2\3binary",
  })

  local bin_stats = basket.get_file_stats(root .. "/blob.bin")
  expect.equality(bin_stats.binary, true)

  local text_stats = basket.get_file_stats(root .. "/big.lua")
  expect.equality(text_stats.binary, false)
  expect.equality(text_stats.lines, 400)
  expect.equality(text_stats.est_tokens > 1000, true)

  Config.setup({ preset = "edge_8gb", low_power = true })
  basket.add("big.lua", { workspace_root = root })
  local summary = basket.budget_summary({ workspace_root = root })
  expect.equality(summary.count, 1)
  expect.equality(summary.context_budget_tokens, 819)
  expect.equality(summary.over_budget, true)
end

T["context.build_context_blocks expands @basket and honors auto_attach"] = function()
  local root = make_workspace({
    ["routes.lua"] = "local M = {}\nreturn M\n",
  })
  basket.add("routes.lua", { workspace_root = root })

  local blocks = context.build_context_blocks("Inspect @basket please", { workspace_root = root })
  expect.equality(#blocks, 1)
  expect.equality(blocks[1].label, "@basket:routes.lua")
  expect.equality(blocks[1].content:match("return M") ~= nil, true)

  Config.setup({ preset = "edge_8gb", basket = { auto_attach = true } })
  local auto_blocks = context.build_context_blocks("Plain prompt", { workspace_root = root })
  expect.equality(#auto_blocks, 1)
  expect.equality(auto_blocks[1].label, "@basket:routes.lua")
end

T["native ui.basket opens float, deletes line, and confirms updated files"] = function()
  local root = make_workspace({
    ["one.lua"] = "return 1\n",
    ["two.lua"] = "return 2\n",
  })
  basket.add("one.lua", { workspace_root = root })
  basket.add("two.lua", { workspace_root = root })

  local confirmed = nil
  local handle = ui_basket.open({
    workspace_root = root,
    on_confirm = function(files)
      confirmed = files
    end,
  })

  expect.equality(vim.api.nvim_win_is_valid(handle.win), true)
  local lines = vim.api.nvim_buf_get_lines(handle.buf, 0, -1, false)
  expect.equality(#lines, 2)
  expect.equality(lines[1]:match("one%.lua") ~= nil, true)

  -- Delete first line via native buffer edit and confirm with <CR>
  vim.api.nvim_buf_set_lines(handle.buf, 0, 1, false, {})
  vim.api.nvim_set_current_win(handle.win)
  vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("<CR>", true, false, true), "x", false)

  expect.no_equality(confirmed, nil)
  expect.equality(#confirmed, 1)
  expect.equality(confirmed[1]:match("two%.lua$") ~= nil, true)
  expect.equality(basket.count({ workspace_root = root }), 1)
end

return T

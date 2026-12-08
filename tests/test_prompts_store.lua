local new_set = MiniTest.new_set
local expect = MiniTest.expect

local store = require("chatollama.prompts.store")

local tmp_dirs = {}

local function make_temp_dir()
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir, "p")
  table.insert(tmp_dirs, dir)
  return dir
end

local function write_text(path, content)
  vim.fn.mkdir(vim.fn.fnamemodify(path, ":h"), "p")
  local fd = assert(io.open(path, "w"))
  fd:write(content)
  fd:close()
end

local T = new_set({
  hooks = {
    post_case = function()
      pcall(vim.api.nvim_del_augroup_by_name, "ChatOllamaPromptsHotReload")
      for _, dir in ipairs(tmp_dirs) do
        vim.fn.delete(dir, "rf")
      end
      tmp_dirs = {}
      store.reload({
        builtin_dir = store.default_builtin_dir(),
        user_dir = vim.fn.tempname() .. "_empty_user",
        project_dir = vim.fn.tempname() .. "_empty_proj",
        enable_project_dir = false,
      })
    end,
  },
})

T["loads all 21 real builtin templates without errors"] = function()
  local user_dir = make_temp_dir()
  local proj_dir = make_temp_dir()
  store.reload({
    builtin_dir = store.default_builtin_dir(),
    user_dir = user_dir,
    project_dir = proj_dir,
    enable_project_dir = false,
  })

  expect.equality(store.get_errors(), {})
  local all = store.list()
  expect.equality(#all, 21)

  local fix_bugs = store.get("fix_bugs")
  assert(fix_bugs, "expected fix_bugs template")
  expect.equality(fix_bugs.source_layer, "builtin")
  expect.equality(fix_bugs.meta.mode, "edit")
  expect.equality(fix_bugs.meta.strategy, "diff_inline")

  local rendered, tpl = store.render("translate", { input = "hello world" })
  assert(rendered and tpl, "expected rendered prompt and template")
  expect.equality(rendered:match("into english") ~= nil, true)
  expect.equality(rendered:match("hello world") ~= nil, true)
end

T["resolves 3-layer precedence: builtin < user < project (opt-in)"] = function()
  local user_dir = make_temp_dir()
  local proj_dir = make_temp_dir()

  write_text(
    user_dir .. "/coding/fix_bugs.md",
    [[---
id: fix_bugs
title: User Fix Bugs
category: coding
mode: edit
---
USER OVERRIDE: {{input}}
]]
  )

  write_text(
    proj_dir .. "/coding/fix_bugs.md",
    [[---
id: fix_bugs
title: Project Fix Bugs
category: coding
mode: edit
---
PROJECT OVERRIDE: {{input}}
]]
  )

  -- Without enable_project_dir, user wins over builtin
  store.reload({
    builtin_dir = store.default_builtin_dir(),
    user_dir = user_dir,
    project_dir = proj_dir,
    enable_project_dir = false,
  })
  local tpl_user = store.get("fix_bugs")
  assert(tpl_user, "expected user layer template")
  expect.equality(tpl_user.source_layer, "user")
  expect.equality(tpl_user.meta.title, "User Fix Bugs")

  -- With enable_project_dir = true, project wins over user
  store.reload({
    builtin_dir = store.default_builtin_dir(),
    user_dir = user_dir,
    project_dir = proj_dir,
    enable_project_dir = true,
  })
  local tpl_proj = store.get("fix_bugs")
  assert(tpl_proj, "expected project layer template")
  expect.equality(tpl_proj.source_layer, "project")
  expect.equality(tpl_proj.meta.title, "Project Fix Bugs")
end

T["supports copy_on_write, create, clone, reset, and delete"] = function()
  local user_dir = make_temp_dir()
  local opts = {
    builtin_dir = store.default_builtin_dir(),
    user_dir = user_dir,
    enable_project_dir = false,
  }
  store.reload(opts)

  -- Cannot delete builtin directly
  local del_builtin_ok, del_builtin_err = store.delete("fix_bugs", opts)
  expect.equality(del_builtin_ok, false)
  assert(del_builtin_err, "expected builtin delete error")
  expect.equality(del_builtin_err:match("Cannot delete builtin") ~= nil, true)

  -- copy_on_write copies builtin to user layer preserving builtin file
  local cow_path, cow_err = store.copy_on_write("fix_bugs", opts)
  expect.equality(cow_err, nil)
  assert(cow_path, "expected copy-on-write path")
  expect.equality(vim.fn.filereadable(cow_path), 1)
  local tpl_after_cow = store.get("fix_bugs")
  assert(tpl_after_cow, "expected template after CoW")
  expect.equality(tpl_after_cow.source_layer, "user")
  expect.no_equality(tpl_after_cow.builtin_path, nil)

  -- reset removes user override and restores builtin
  local reset_ok, reset_err = store.reset("fix_bugs", opts)
  expect.equality(reset_err, nil)
  expect.equality(reset_ok, true)
  expect.equality(vim.fn.filereadable(cow_path), 0)
  local tpl_after_reset = store.get("fix_bugs")
  assert(tpl_after_reset, "expected template after reset")
  expect.equality(tpl_after_reset.source_layer, "builtin")

  -- create + clone (with % in title & category override) + delete user template
  local bad_cat_path, bad_cat_err = store.create("bad_cat", "invalid_cat", opts)
  expect.equality(bad_cat_path, nil)
  assert(bad_cat_err, "expected invalid category error")
  expect.equality(bad_cat_err:match("Invalid template category") ~= nil, true)

  local new_path, new_err = store.create("custom_review", "coding", opts)
  expect.equality(new_err, nil)
  assert(new_path, "expected created path")
  local created = store.get("custom_review")
  assert(created, "expected created template")
  expect.equality(created.source_layer, "user")

  local clone_path, clone_err = store.clone("custom_review", "custom_review_v2", {
    builtin_dir = opts.builtin_dir,
    user_dir = opts.user_dir,
    enable_project_dir = false,
    category = "agent",
    title = "100% Safe Review",
  })
  expect.equality(clone_err, nil)
  assert(clone_path, "expected cloned path")
  local cloned = store.get("custom_review_v2")
  assert(cloned, "expected cloned template")
  expect.equality(cloned.id, "custom_review_v2")
  expect.equality(cloned.meta.category, "agent")
  expect.equality(cloned.meta.title, "100% Safe Review")

  local del_ok, del_err = store.delete("custom_review", opts)
  expect.equality(del_err, nil)
  expect.equality(del_ok, true)
  expect.equality(store.get("custom_review"), nil)
end

T["hot-reloads and reports diagnostics via BufWritePost"] = function()
  local user_dir = make_temp_dir()
  local opts = {
    builtin_dir = store.default_builtin_dir(),
    user_dir = user_dir,
    enable_project_dir = false,
  }
  store.reload(opts)
  store.setup_hot_reload(opts)

  local target = user_dir .. "/coding/live_tpl.md"
  write_text(
    target,
    [[---
id: live_tpl
title: Live Initial
category: coding
mode: chat
---
Initial body
]]
  )

  vim.cmd.edit(vim.fn.fnameescape(target))
  local bufnr = vim.api.nvim_get_current_buf()

  -- Write invalid frontmatter (missing title) and trigger BufWritePost
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, {
    "---",
    "id: live_tpl",
    "category: coding",
    "mode: chat",
    "---",
    "Updated body",
  })
  vim.cmd("silent write")

  local diags_err = vim.diagnostic.get(bufnr)
  expect.equality(#diags_err > 0, true)

  -- Fix frontmatter and save again -> clears diagnostics and reloads registry
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, {
    "---",
    "id: live_tpl",
    "title: Live Updated",
    "category: coding",
    "mode: chat",
    "---",
    "Updated body",
  })
  vim.cmd("silent write")

  local diags_ok = vim.diagnostic.get(bufnr)
  expect.equality(#diags_ok, 0)
  local reloaded = store.get("live_tpl")
  assert(reloaded, "expected reloaded template")
  expect.equality(reloaded.meta.title, "Live Updated")

  vim.api.nvim_buf_delete(bufnr, { force = true })
end

return T

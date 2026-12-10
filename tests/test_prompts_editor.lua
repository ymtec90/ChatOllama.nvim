local new_set = MiniTest.new_set
local expect = MiniTest.expect

local editor = require("chatollama.prompts.editor")
local store = require("chatollama.prompts.store")

local orig_select
local orig_input
local orig_notify
local tmp_dirs = {}

local function make_temp_dir()
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir, "p")
  table.insert(tmp_dirs, dir)
  return dir
end

local T = new_set({
  hooks = {
    pre_case = function()
      orig_select = vim.ui.select
      orig_input = vim.ui.input
      orig_notify = vim.notify
      ---@diagnostic disable-next-line: duplicate-set-field
      vim.notify = function() end
    end,
    post_case = function()
      vim.ui.select = orig_select
      vim.ui.input = orig_input
      vim.notify = orig_notify
      for _, dir in ipairs(tmp_dirs) do
        vim.fn.delete(dir, "rf")
      end
      tmp_dirs = {}
      store.reload({
        builtin_dir = store.default_builtin_dir(),
        user_dir = vim.fn.tempname() .. "_empty_user",
        enable_project_dir = false,
      })
    end,
  },
})

T["list formats items and dispatches selected template"] = function()
  local user_dir = make_temp_dir()
  store.reload({
    builtin_dir = store.default_builtin_dir(),
    user_dir = user_dir,
    enable_project_dir = false,
  })

  local formatted = {}
  local selected = nil

  ---@diagnostic disable-next-line: duplicate-set-field
  vim.ui.select = function(items, opts, on_choice)
    for _, item in ipairs(items) do
      table.insert(formatted, opts.format_item(item))
    end
    on_choice(items[1])
  end

  editor.list({}, function(choice)
    selected = choice
  end)

  expect.equality(#formatted, 27)
  expect.equality(formatted[1]:match("^%[builtin%] ") ~= nil, true)
  assert(selected, "expected a selected prompt template")
  expect.equality(selected.id, formatted[1]:match("^%[builtin%] ([a-z0-9_]+)"))
end

T["dispatch supports new, edit (copy-on-write), clone, reset, and delete"] = function()
  local user_dir = make_temp_dir()
  local opts = {
    builtin_dir = store.default_builtin_dir(),
    user_dir = user_dir,
    enable_project_dir = false,
    open = false,
    force = true,
  }
  store.reload(opts)

  ---@diagnostic disable-next-line: duplicate-set-field
  vim.ui.input = function(_o, cb)
    cb("my_agent_tpl")
  end
  ---@diagnostic disable-next-line: duplicate-set-field
  vim.ui.select = function(_items, _o, cb)
    cb("agent")
  end

  editor.dispatch("new", {}, opts)
  local created = store.get("my_agent_tpl")
  assert(created, "expected created template")
  expect.equality(created.meta.category, "agent")

  editor.dispatch("edit", { "fix_bugs" }, opts)
  local cow = store.get("fix_bugs")
  assert(cow, "expected copy-on-write template")
  expect.equality(cow.source_layer, "user")

  editor.dispatch("clone", { "fix_bugs", "fix_bugs_strict" }, opts)
  local cloned = store.get("fix_bugs_strict")
  assert(cloned, "expected cloned template")
  expect.equality(cloned.id, "fix_bugs_strict")

  editor.dispatch("reset", { "fix_bugs" }, opts)
  local restored = store.get("fix_bugs")
  assert(restored, "expected restored builtin template")
  expect.equality(restored.source_layer, "builtin")

  editor.dispatch("delete", { "my_agent_tpl" }, opts)
  expect.equality(store.get("my_agent_tpl"), nil)
end

return T

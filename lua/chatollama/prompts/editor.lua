local picker = require("chatollama.ui.picker")
local store = require("chatollama.prompts.store")

local M = {}

local CATEGORIES = { "coding", "agent", "diagnostics", "writing", "persona" }

---@param path string
---@param opts? table
local function open_file(path, opts)
  if opts and opts.open == false then
    return
  end
  vim.cmd.edit(vim.fn.fnameescape(path))
end

---@param tpl table
---@return string
local function format_item(tpl)
  return string.format(
    "[%s] %s — %s (%s · %s)",
    tpl.source_layer,
    tpl.id,
    tpl.meta.title,
    tpl.meta.category,
    tpl.meta.mode
  )
end

---@param opts? table
---@param on_choice? fun(tpl: table)
function M.list(opts, on_choice)
  local items = store.list(opts and opts.filter)
  if #items == 0 then
    vim.notify("No prompt templates found", vim.log.levels.INFO)
    return
  end

  picker.select(items, {
    prompt = "ChatOllama Prompts:",
    format_item = format_item,
    preview_item = function(tpl)
      local lines = { string.format("# %s (%s)", tpl.meta.title, tpl.id), "" }
      for _, l in ipairs(vim.split(tpl.body or "", "\n", { plain = true })) do
        table.insert(lines, l)
      end
      return lines
    end,
  }, function(choice)
    if not choice then
      return
    end
    if on_choice then
      on_choice(choice)
    else
      M.edit(choice.id, opts)
    end
  end)
end

---@param id? string
---@param opts? table
function M.new(id, opts)
  opts = opts or {}

  local function create_with(final_id, category)
    local dest, err = store.create(final_id, category, opts)
    if not dest then
      vim.notify("ChatOllama prompt new: " .. tostring(err), vim.log.levels.ERROR)
      return
    end
    open_file(dest, opts)
    if opts.on_done then
      opts.on_done(dest)
    end
  end

  local function pick_category(final_id)
    if opts.category then
      create_with(final_id, opts.category)
      return
    end
    picker.select(CATEGORIES, { prompt = "Template category:" }, function(cat)
      if cat then
        create_with(final_id, cat)
      end
    end)
  end

  if id and id ~= "" then
    pick_category(id)
    return
  end

  picker.input({ prompt = "New template id (snake_case): " }, function(input_id)
    if input_id and input_id ~= "" then
      pick_category(vim.trim(input_id))
    end
  end)
end

---@param id? string
---@param opts? table
function M.edit(id, opts)
  opts = opts or {}

  local function run_edit(target_id)
    local dest, err = store.copy_on_write(target_id, opts)
    if not dest then
      vim.notify("ChatOllama prompt edit: " .. tostring(err), vim.log.levels.ERROR)
      return
    end
    open_file(dest, opts)
    if opts.on_done then
      opts.on_done(dest)
    end
  end

  if id and id ~= "" then
    run_edit(id)
    return
  end

  M.list(opts, function(choice)
    run_edit(choice.id)
  end)
end

---@param src_id? string
---@param dst_id? string
---@param opts? table
function M.clone(src_id, dst_id, opts)
  opts = opts or {}

  local function run_clone(s_id, d_id)
    local dest, err = store.clone(s_id, d_id, opts)
    if not dest then
      vim.notify("ChatOllama prompt clone: " .. tostring(err), vim.log.levels.ERROR)
      return
    end
    open_file(dest, opts)
    if opts.on_done then
      opts.on_done(dest)
    end
  end

  local function ask_dst(s_id)
    if dst_id and dst_id ~= "" then
      run_clone(s_id, dst_id)
      return
    end
    picker.input({ prompt = "Clone destination id (snake_case): " }, function(input_dst)
      if input_dst and input_dst ~= "" then
        run_clone(s_id, vim.trim(input_dst))
      end
    end)
  end

  if src_id and src_id ~= "" then
    ask_dst(src_id)
    return
  end

  M.list(opts, function(choice)
    ask_dst(choice.id)
  end)
end

---@param id? string
---@param opts? table
function M.reset(id, opts)
  opts = opts or {}

  local function run_reset(target_id)
    local function do_reset()
      local ok, err = store.reset(target_id, opts)
      if not ok then
        vim.notify("ChatOllama prompt reset: " .. tostring(err), vim.log.levels.ERROR)
      else
        vim.notify("Reset template '" .. target_id .. "' to builtin", vim.log.levels.INFO)
      end
      if opts.on_done then
        opts.on_done(ok, err)
      end
    end

    if opts.force then
      do_reset()
      return
    end

    picker.select({ "Yes", "No" }, {
      prompt = string.format("Reset '%s' to builtin (removes user override)?", target_id),
    }, function(choice)
      if choice == "Yes" then
        do_reset()
      end
    end)
  end

  if id and id ~= "" then
    run_reset(id)
    return
  end

  M.list({ filter = { source_layer = "user" } }, function(choice)
    run_reset(choice.id)
  end)
end

---@param id? string
---@param opts? table
function M.delete(id, opts)
  opts = opts or {}

  local function run_delete(target_id)
    local function do_delete()
      local ok, err = store.delete(target_id, opts)
      if not ok then
        vim.notify("ChatOllama prompt delete: " .. tostring(err), vim.log.levels.ERROR)
      else
        vim.notify("Deleted user template '" .. target_id .. "'", vim.log.levels.INFO)
      end
      if opts.on_done then
        opts.on_done(ok, err)
      end
    end

    if opts.force then
      do_delete()
      return
    end

    picker.select({ "Yes", "No" }, {
      prompt = string.format("Delete user template '%s'?", target_id),
    }, function(choice)
      if choice == "Yes" then
        do_delete()
      end
    end)
  end

  if id and id ~= "" then
    run_delete(id)
    return
  end

  M.list({ filter = { source_layer = "user" } }, function(choice)
    run_delete(choice.id)
  end)
end

---@param subcmd? string
---@param args? string[]
---@param opts? table
function M.dispatch(subcmd, args, opts)
  args = args or {}
  local cmd = subcmd or "list"
  if cmd == "list" then
    M.list(opts)
  elseif cmd == "new" then
    M.new(args[1], opts)
  elseif cmd == "edit" then
    M.edit(args[1], opts)
  elseif cmd == "clone" then
    M.clone(args[1], args[2], opts)
  elseif cmd == "reset" then
    M.reset(args[1], opts)
  elseif cmd == "delete" then
    M.delete(args[1], opts)
  else
    vim.notify("Unknown prompt subcommand: " .. tostring(cmd), vim.log.levels.WARN)
  end
end

return M

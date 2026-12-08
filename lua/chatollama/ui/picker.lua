local Config = require("chatollama.config")

local M = {}

---@param preferred? string
---@return "native"|"snacks"|"fzf-lua"|"telescope"
function M.detect_backend(preferred)
  local pref = preferred or (Config.options.ui and Config.options.ui.picker) or "auto"
  if pref == "native" then
    return "native"
  end

  if pref == "snacks" or pref == "auto" then
    local ok = pcall(require, "snacks.picker")
    if ok then
      return "snacks"
    end
  end

  if pref == "fzf-lua" or pref == "auto" then
    local ok = pcall(require, "fzf-lua")
    if ok then
      return "fzf-lua"
    end
  end

  if pref == "telescope" or pref == "auto" then
    local ok = pcall(require, "telescope.pickers")
    if ok then
      return "telescope"
    end
  end

  return "native"
end

---@param items any[]
---@param opts? { prompt?: string, format_item?: (fun(item: any): string), preview_item?: (fun(item: any): string[]), backend?: string }
---@param on_choice fun(choice?: any, idx?: integer)
function M.select(items, opts, on_choice)
  opts = opts or {}
  local backend = M.detect_backend(opts.backend)

  if backend == "snacks" then
    local ok, snacks_picker = pcall(require, "snacks.picker")
    if ok and type(snacks_picker.select) == "function" then
      snacks_picker.select(items, {
        prompt = opts.prompt,
        format_item = opts.format_item,
      }, on_choice)
      return
    end
  elseif backend == "fzf-lua" then
    local ok, fzf = pcall(require, "fzf-lua")
    if ok and type(fzf.fzf_exec) == "function" then
      local labels = {}
      local by_label = {}
      for idx, item in ipairs(items) do
        local label = opts.format_item and opts.format_item(item) or tostring(item)
        local key = string.format("%d: %s", idx, label)
        table.insert(labels, key)
        by_label[key] = { item = item, idx = idx }
      end

      local previewer = nil
      if opts.preview_item then
        local ok_builtin, builtin = pcall(require, "fzf-lua.previewer.builtin")
        if ok_builtin and builtin and builtin.base and builtin.base.extend then
          local preview_cls = builtin.base:extend()
          function preview_cls:populate_preview_buf(entry_str)
            local tmpbuf = self:get_tmp_buffer()
            local entry = by_label[entry_str]
            local lines = entry and opts.preview_item(entry.item) or {}
            vim.api.nvim_buf_set_lines(tmpbuf, 0, -1, false, lines or {})
            self:set_preview_buf(tmpbuf)
          end
          previewer = preview_cls
        end
      end

      fzf.fzf_exec(labels, {
        prompt = (opts.prompt or "Select") .. "> ",
        previewer = previewer,
        actions = {
          ["default"] = function(selected)
            local entry = selected and selected[1] and by_label[selected[1]]
            if entry then
              on_choice(entry.item, entry.idx)
            else
              on_choice(nil)
            end
          end,
        },
      })
      return
    end
  elseif backend == "telescope" then
    local ok_pickers, pickers = pcall(require, "telescope.pickers")
    local ok_finders, finders = pcall(require, "telescope.finders")
    local ok_conf, conf = pcall(require, "telescope.config")
    local ok_actions, actions = pcall(require, "telescope.actions")
    local ok_state, action_state = pcall(require, "telescope.actions.state")
    if ok_pickers and ok_finders and ok_conf and ok_actions and ok_state then
      local previewer = nil
      if opts.preview_item then
        local ok_prev, previewers = pcall(require, "telescope.previewers")
        if ok_prev then
          previewer = previewers.new_buffer_previewer({
            define_preview = function(self, entry)
              local lines = opts.preview_item(entry.value)
              vim.api.nvim_buf_set_lines(self.state.bufnr, 0, -1, false, lines or {})
            end,
          })
        end
      end
      pickers
        .new({}, {
          prompt_title = opts.prompt or "Select",
          finder = finders.new_table({
            results = items,
            entry_maker = function(item)
              local label = opts.format_item and opts.format_item(item) or tostring(item)
              return { value = item, display = label, ordinal = label }
            end,
          }),
          sorter = conf.values.generic_sorter({}),
          previewer = previewer,
          attach_mappings = function(prompt_bufnr)
            actions.select_default:replace(function()
              actions.close(prompt_bufnr)
              local sel = action_state.get_selected_entry()
              on_choice(sel and sel.value or nil)
            end)
            return true
          end,
        })
        :find()
      return
    end
  end

  vim.ui.select(items, {
    prompt = opts.prompt or "Select:",
    format_item = opts.format_item,
  }, on_choice)
end

---@param opts? { prompt?: string, default?: string }
---@param on_confirm fun(input?: string)
function M.input(opts, on_confirm)
  opts = opts or {}
  vim.ui.input({
    prompt = opts.prompt or "Input: ",
    default = opts.default,
  }, on_confirm)
end

return M

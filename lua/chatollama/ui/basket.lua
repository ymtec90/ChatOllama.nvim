local basket = require("chatollama.context.basket")
local winbar = require("chatollama.ui.winbar")

local M = {}

local state = {
  win = nil,
  buf = nil,
  workspace_root = nil,
  source_buf = nil,
  on_confirm = nil,
}

function M.close()
  if state.win and vim.api.nvim_win_is_valid(state.win) then
    vim.api.nvim_win_close(state.win, true)
  end
  if state.buf and vim.api.nvim_buf_is_valid(state.buf) then
    pcall(vim.api.nvim_buf_delete, state.buf, { force = true })
  end
  state.win = nil
  state.buf = nil
  state.on_confirm = nil
end

---@return string
local function build_title()
  local summary = basket.budget_summary({ workspace_root = state.workspace_root })
  local warn = summary.over_budget and " [OVER BUDGET]" or ""
  return string.format(
    " Context Basket (%d files · ~%s / %s ctx tok)%s ",
    summary.count,
    winbar.format_tokens(summary.total_tokens),
    winbar.format_tokens(summary.context_budget_tokens),
    warn
  )
end

local function render()
  if not state.buf or not vim.api.nvim_buf_is_valid(state.buf) then
    return
  end
  local items = basket.list({ workspace_root = state.workspace_root })
  local lines = {}
  for _, item in ipairs(items) do
    local tok_str = item.stats.binary and "binary" or ("~" .. tostring(item.stats.est_tokens) .. " tok")
    table.insert(
      lines,
      string.format("%s │ %d lines │ %s │ %s", item.rel_path, item.stats.lines, item.stats.size_str, tok_str)
    )
  end
  if #lines == 0 then
    lines = { "" }
  end
  vim.api.nvim_buf_set_lines(state.buf, 0, -1, false, lines)

  if state.win and vim.api.nvim_win_is_valid(state.win) then
    pcall(vim.api.nvim_win_set_config, state.win, {
      title = build_title(),
      title_pos = "center",
    })
  end
end

---@return string[]
local function parse_buffer_paths()
  if not state.buf or not vim.api.nvim_buf_is_valid(state.buf) then
    return {}
  end
  local lines = vim.api.nvim_buf_get_lines(state.buf, 0, -1, false)
  local paths = {}
  for _, line in ipairs(lines) do
    local trimmed = vim.trim(line)
    if trimmed ~= "" then
      local rel = vim.split(trimmed, " │ ", { plain = true })[1]
      if rel and vim.trim(rel) ~= "" then
        table.insert(paths, vim.trim(rel))
      end
    end
  end
  return paths
end

---@param opts? { workspace_root?: string, source_buf?: integer, on_confirm?: fun(files: string[]) }
---@return { win: integer, buf: integer, close: fun() }
function M.open(opts)
  opts = opts or {}
  M.close()

  state.workspace_root = opts.workspace_root
  state.source_buf = opts.source_buf or vim.api.nvim_get_current_buf()
  state.on_confirm = opts.on_confirm

  local buf = vim.api.nvim_create_buf(false, true)
  state.buf = buf
  vim.api.nvim_set_option_value("buftype", "nofile", { buf = buf })
  vim.api.nvim_set_option_value("bufhidden", "wipe", { buf = buf })
  vim.api.nvim_set_option_value("swapfile", false, { buf = buf })
  vim.api.nvim_set_option_value("modifiable", true, { buf = buf })

  local width = math.max(50, math.floor(vim.o.columns * 0.65))
  local height = math.max(8, math.floor(vim.o.lines * 0.45))
  local row = math.floor((vim.o.lines - height) / 2)
  local col = math.floor((vim.o.columns - width) / 2)

  local win = vim.api.nvim_open_win(buf, true, {
    relative = "editor",
    row = row,
    col = col,
    width = width,
    height = height,
    border = "rounded",
    title = build_title(),
    title_pos = "center",
    footer = " [dd] remove | [a] add buf | [c] clear | [<CR>] confirm & review | [q] close ",
    footer_pos = "center",
  })
  state.win = win
  vim.api.nvim_set_option_value("number", false, { win = win })
  vim.api.nvim_set_option_value("relativenumber", false, { win = win })
  vim.api.nvim_set_option_value("cursorline", true, { win = win })

  render()

  local kopts = { buffer = buf, silent = true, nowait = true }
  vim.keymap.set("n", "q", M.close, vim.tbl_extend("force", kopts, { desc = "Close basket" }))
  vim.keymap.set("n", "<Esc>", M.close, vim.tbl_extend("force", kopts, { desc = "Close basket" }))

  vim.keymap.set("n", "a", function()
    local ok, res = basket.add_current_buffer({
      bufnr = state.source_buf,
      workspace_root = state.workspace_root,
    })
    if not ok then
      vim.notify("ChatOllama basket: " .. tostring(res), vim.log.levels.WARN)
    else
      render()
    end
  end, vim.tbl_extend("force", kopts, { desc = "Add source buffer to basket" }))

  vim.keymap.set("n", "c", function()
    basket.clear({ workspace_root = state.workspace_root })
    render()
  end, vim.tbl_extend("force", kopts, { desc = "Clear basket" }))

  vim.keymap.set("n", "<CR>", function()
    local parsed = parse_buffer_paths()
    local saved = basket.set_files(parsed, { workspace_root = state.workspace_root })
    local cb = state.on_confirm
    M.close()
    if cb then
      cb(saved)
    end
  end, vim.tbl_extend("force", kopts, { desc = "Confirm basket" }))

  return {
    win = win,
    buf = buf,
    close = M.close,
  }
end

return M

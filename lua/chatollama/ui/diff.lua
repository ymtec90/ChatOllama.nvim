local picker = require("chatollama.ui.picker")

local M = {}

local NS = vim.api.nvim_create_namespace("ChatOllamaDiffNS")

---@type table<integer, table>
local active_sessions = {}

---@class ChatOllamaDiffHunk
---@field old_start integer
---@field old_count integer
---@field new_start integer
---@field new_count integer
---@field old_lines string[]
---@field new_lines string[]

---@param lines string[]
---@param start_idx integer
---@param count integer
---@return string[]
local function slice_lines(lines, start_idx, count)
  local out = {}
  if count <= 0 then
    return out
  end
  for i = start_idx, start_idx + count - 1 do
    if lines[i] ~= nil then
      table.insert(out, lines[i])
    end
  end
  return out
end

---@param old_lines string[]
---@param new_lines string[]
---@return ChatOllamaDiffHunk[]
function M.compute_hunks(old_lines, new_lines)
  local old_text = #old_lines > 0 and (table.concat(old_lines, "\n") .. "\n") or ""
  local new_text = #new_lines > 0 and (table.concat(new_lines, "\n") .. "\n") or ""
  ---@type integer[][]
  local indices = vim.diff(old_text, new_text, { result_type = "indices" })
  local hunks = {}

  for _, entry in ipairs(indices or {}) do
    local old_start, old_count, new_start, new_count = entry[1], entry[2], entry[3], entry[4]
    table.insert(hunks, {
      old_start = old_start,
      old_count = old_count,
      new_start = new_start,
      new_count = new_count,
      old_lines = slice_lines(old_lines, old_start, old_count),
      new_lines = slice_lines(new_lines, new_start, new_count),
    })
  end

  return hunks
end

---@param base_line integer
---@param hunk ChatOllamaDiffHunk
---@return integer, integer
local function hunk_zero_range(base_line, hunk)
  if hunk.old_count > 0 then
    local z_start = (base_line - 1) + (hunk.old_start - 1)
    return z_start, z_start + hunk.old_count
  end
  local z_start = (base_line - 1) + hunk.old_start
  return z_start, z_start
end

---@param opts { bufnr?: integer, start_line?: integer, end_line?: integer, old_lines?: string[], new_lines: string[], on_accept?: fun(), on_reject?: fun(), on_refine?: fun(instruction: string) }
---@return table?
function M.open(opts)
  opts = opts or {}
  local bufnr = opts.bufnr or vim.api.nvim_get_current_buf()
  local start_line = opts.start_line or 1
  local end_line = opts.end_line or vim.api.nvim_buf_line_count(bufnr)
  local old_lines = opts.old_lines or vim.api.nvim_buf_get_lines(bufnr, start_line - 1, end_line, false)
  local new_lines = opts.new_lines or {}

  local hunks = M.compute_hunks(old_lines, new_lines)
  if #hunks == 0 then
    vim.notify("ChatOllama diff: no changes detected", vim.log.levels.INFO)
    return nil
  end

  if active_sessions[bufnr] and active_sessions[bufnr].is_open() then
    active_sessions[bufnr].reject()
  end

  local current_idx = 1
  local current_end_line = start_line + #old_lines - 1
  if #old_lines == 0 then
    current_end_line = start_line - 1
  end

  local split_win = nil
  local split_buf = nil
  local open_flag = true
  local saved_keymaps = {}
  local mapped_lhs = { "a", "A", "r", "d", "e", "]h", "[h" }

  vim.api.nvim_buf_call(bufnr, function()
    for _, lhs in ipairs(mapped_lhs) do
      local existing = vim.fn.maparg(lhs, "n", false, true)
      if type(existing) == "table" and existing.lhs and existing.buffer == 1 then
        saved_keymaps[lhs] = existing
      end
    end
  end)

  local function close_split()
    if split_win and vim.api.nvim_win_is_valid(split_win) then
      vim.api.nvim_win_close(split_win, true)
    end
    split_win = nil
    split_buf = nil
  end

  local function render_extmarks()
    if not vim.api.nvim_buf_is_valid(bufnr) then
      return
    end
    vim.api.nvim_buf_clear_namespace(bufnr, NS, 0, -1)
    if not open_flag then
      return
    end

    local line_count = vim.api.nvim_buf_line_count(bufnr)
    for idx, hunk in ipairs(hunks) do
      local z_start, z_end = hunk_zero_range(start_line, hunk)
      local marker = (idx == current_idx) and "▶ " or "  "

      if hunk.old_count > 0 then
        for row = z_start, math.min(z_end - 1, line_count - 1) do
          vim.api.nvim_buf_set_extmark(bufnr, NS, row, 0, {
            line_hl_group = "ChatOllamaDiffDel",
            sign_text = idx == current_idx and "-" or nil,
            sign_hl_group = "ChatOllamaDiffDel",
          })
        end
      end

      if #hunk.new_lines > 0 then
        local virt_lines = {}
        for _, nl in ipairs(hunk.new_lines) do
          table.insert(virt_lines, { { marker .. "+ " .. nl, "ChatOllamaDiffAdd" } })
        end
        local anchor = hunk.old_count > 0 and math.min(z_end - 1, line_count - 1) or math.max(0, z_start - 1)
        local above = (hunk.old_count == 0 and z_start == 0)
        if line_count > 0 then
          vim.api.nvim_buf_set_extmark(bufnr, NS, math.min(anchor, line_count - 1), 0, {
            virt_lines = virt_lines,
            virt_lines_above = above,
          })
        end
      end
    end
  end

  local session = {}

  function session.close()
    if not open_flag then
      return
    end
    open_flag = false
    if active_sessions[bufnr] == session then
      active_sessions[bufnr] = nil
    end
    close_split()
    if vim.api.nvim_buf_is_valid(bufnr) then
      vim.api.nvim_buf_clear_namespace(bufnr, NS, 0, -1)
      vim.api.nvim_buf_call(bufnr, function()
        for _, lhs in ipairs(mapped_lhs) do
          pcall(vim.keymap.del, "n", lhs, { buffer = bufnr })
          if saved_keymaps[lhs] then
            pcall(vim.fn.mapset, "n", false, saved_keymaps[lhs])
          end
        end
      end)
    end
  end

  function session.is_open()
    return open_flag
  end

  function session.get_hunks()
    return hunks
  end

  function session.next_hunk()
    if #hunks == 0 then
      return current_idx
    end
    current_idx = (current_idx % #hunks) + 1
    render_extmarks()
    return current_idx
  end

  function session.prev_hunk()
    if #hunks == 0 then
      return current_idx
    end
    current_idx = ((current_idx - 2) % #hunks) + 1
    render_extmarks()
    return current_idx
  end

  function session.toggle_view()
    if split_win and vim.api.nvim_win_is_valid(split_win) then
      close_split()
      return false
    end

    local old_text = #old_lines > 0 and (table.concat(old_lines, "\n") .. "\n") or ""
    local new_text = #new_lines > 0 and (table.concat(new_lines, "\n") .. "\n") or ""
    ---@type string
    local unified = vim.diff(old_text, new_text, { result_type = "unified" })
    local diff_lines = vim.split(unified or "", "\n", { plain = true })

    split_buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_set_option_value("buftype", "nofile", { buf = split_buf })
    vim.api.nvim_set_option_value("bufhidden", "wipe", { buf = split_buf })
    vim.api.nvim_set_option_value("filetype", "diff", { buf = split_buf })
    vim.api.nvim_buf_set_lines(split_buf, 0, -1, false, diff_lines)
    vim.api.nvim_set_option_value("modifiable", false, { buf = split_buf })

    local height = math.min(18, math.max(6, #diff_lines + 1))
    split_win = vim.api.nvim_open_win(split_buf, false, {
      split = "below",
      height = height,
    })
    return true
  end

  function session.accept_hunk(idx)
    local target_idx = idx or current_idx
    local hunk = hunks[target_idx]
    if not hunk then
      return false
    end

    local z_start, z_end = hunk_zero_range(start_line, hunk)
    vim.api.nvim_buf_set_lines(bufnr, z_start, z_end, false, hunk.new_lines)

    local delta = #hunk.new_lines - #hunk.old_lines
    current_end_line = current_end_line + delta
    table.remove(hunks, target_idx)

    for _, rem in ipairs(hunks) do
      if rem.old_start > hunk.old_start then
        rem.old_start = rem.old_start + delta
      end
    end

    if current_idx > #hunks then
      current_idx = math.max(1, #hunks)
    end

    if #hunks == 0 then
      session.close()
      if opts.on_accept then
        opts.on_accept()
      end
    else
      render_extmarks()
    end
    return true
  end

  function session.accept_all()
    if not open_flag then
      return false
    end
    local z_start = start_line - 1
    local z_end = current_end_line
    vim.api.nvim_buf_set_lines(bufnr, z_start, z_end, false, new_lines)
    session.close()
    if opts.on_accept then
      opts.on_accept()
    end
    return true
  end

  function session.reject()
    session.close()
    if opts.on_reject then
      opts.on_reject()
    end
  end

  local key_opts = { buffer = bufnr, silent = true, nowait = true }
  vim.keymap.set("n", "a", function()
    session.accept_hunk()
  end, vim.tbl_extend("force", key_opts, { desc = "Accept current diff hunk" }))
  vim.keymap.set("n", "A", function()
    session.accept_all()
  end, vim.tbl_extend("force", key_opts, { desc = "Accept all diff changes" }))
  vim.keymap.set("n", "r", function()
    session.reject()
  end, vim.tbl_extend("force", key_opts, { desc = "Reject diff" }))
  vim.keymap.set("n", "d", function()
    session.toggle_view()
  end, vim.tbl_extend("force", key_opts, { desc = "Toggle unified diff preview" }))
  vim.keymap.set("n", "]h", function()
    session.next_hunk()
  end, vim.tbl_extend("force", key_opts, { desc = "Next diff hunk" }))
  vim.keymap.set("n", "[h", function()
    session.prev_hunk()
  end, vim.tbl_extend("force", key_opts, { desc = "Previous diff hunk" }))
  vim.keymap.set("n", "e", function()
    if not opts.on_refine then
      return
    end
    picker.input({ prompt = "Refine edit instruction: " }, function(instr)
      if instr and instr ~= "" then
        session.close()
        opts.on_refine(instr)
      end
    end)
  end, vim.tbl_extend("force", key_opts, { desc = "Refine edit instruction" }))

  render_extmarks()
  active_sessions[bufnr] = session
  return session
end

return M

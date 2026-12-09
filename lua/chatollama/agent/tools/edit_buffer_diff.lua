local policy = require("chatollama.agent.policy")
local diff = require("chatollama.ui.diff")

local M = {}

M.name = "edit_buffer_diff"
M.level = policy.LEVELS.BUFFER_WRITE
M.schema = {
  type = "function",
  ["function"] = {
    name = "edit_buffer_diff",
    description = "Propose exact search/replace hunks for a workspace file via interactive diff preview.",
    parameters = {
      type = "object",
      properties = {
        path = { type = "string", description = "Target workspace file path" },
        hunks = {
          type = "array",
          items = {
            type = "object",
            properties = {
              search = { type = "string", description = "Exact text block to replace" },
              replace = { type = "string", description = "Replacement text block" },
            },
            required = { "search", "replace" },
          },
        },
      },
      required = { "path", "hunks" },
    },
  },
}

---@param safe_path string
---@return integer?, string?
local function ensure_loaded_buffer(safe_path)
  local target_real = vim.uv.fs_realpath(safe_path) or safe_path
  for _, b in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_valid(b) then
      local name = vim.api.nvim_buf_get_name(b)
      if name ~= "" then
        local b_real = vim.uv.fs_realpath(name) or vim.fs.normalize(name)
        if b_real == target_real then
          if not vim.api.nvim_buf_is_loaded(b) then
            vim.fn.bufload(b)
          end
          return b, nil
        end
      end
    end
  end

  if vim.fn.filereadable(safe_path) == 0 then
    return nil, string.format("Target file does not exist: %s", safe_path)
  end

  local bufnr = vim.fn.bufadd(safe_path)
  vim.fn.bufload(bufnr)
  return bufnr, nil
end

---@param text string
---@param hunks table[]
---@return string?, string?
local function apply_hunks_to_text(text, hunks)
  local current = text
  for idx, hunk in ipairs(hunks) do
    if type(hunk) ~= "table" or type(hunk.search) ~= "string" or type(hunk.replace) ~= "string" then
      return nil, string.format("Hunk #%d must contain string fields 'search' and 'replace'", idx)
    end
    if hunk.search == "" then
      return nil, string.format("Hunk #%d has empty 'search' text", idx)
    end
    local start_idx, end_idx = current:find(hunk.search, 1, true)
    if not start_idx or not end_idx then
      return nil, string.format("Hunk #%d search text not found in file", idx)
    end
    current = current:sub(1, start_idx - 1) .. hunk.replace .. current:sub(end_idx + 1)
  end
  return current, nil
end

---@param args? table
---@param ctx? table
---@param cb fun(res: table)
function M.run(args, ctx, cb)
  args = args or {}
  ctx = ctx or {}

  local root = policy.get_workspace_root(ctx)
  local safe_path, path_err = policy.resolve_safe_path(args.path, root)
  if not safe_path then
    cb({ ok = false, error = path_err })
    return
  end

  local hunks = args.hunks
  if type(hunks) ~= "table" or #hunks == 0 then
    if type(args.search) == "string" and type(args.replace) == "string" then
      hunks = { { search = args.search, replace = args.replace } }
    else
      cb({ ok = false, error = "Parameter 'hunks' must be a non-empty array of { search, replace }" })
      return
    end
  end

  local bufnr, buf_err = ensure_loaded_buffer(safe_path)
  if not bufnr then
    cb({ ok = false, error = buf_err })
    return
  end

  local old_lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local old_text = table.concat(old_lines, "\n")
  local new_text, hunk_err = apply_hunks_to_text(old_text, hunks)
  if not new_text then
    cb({ ok = false, error = hunk_err })
    return
  end

  if new_text == old_text then
    cb({ ok = true, approved = false, unchanged = true, content = "No changes produced by hunks." })
    return
  end

  local new_lines = vim.split(new_text, "\n", { plain = true })
  local settled = false

  local function finish(res)
    if settled then
      return
    end
    settled = true
    cb(res)
  end

  local open_diff = ctx.open_diff or diff.open
  if not ctx.open_diff and vim.fn.bufwinid(bufnr) == -1 then
    vim.cmd("topleft split")
    local preview_win = vim.api.nvim_get_current_win()
    vim.api.nvim_win_set_buf(preview_win, bufnr)
  end
  if not ctx.open_diff then
    vim.notify(
      string.format(
        "ChatOllama diff preview for %s (a: accept hunk, A: accept all, r: reject)",
        vim.fs.basename(safe_path)
      ),
      vim.log.levels.INFO
    )
  end
  local session = open_diff({
    bufnr = bufnr,
    start_line = 1,
    end_line = #old_lines,
    old_lines = old_lines,
    new_lines = new_lines,
    on_accept = function()
      finish({
        ok = true,
        approved = true,
        path = safe_path,
        bufnr = bufnr,
        content = string.format("Edit approved and applied to buffer %s (%d hunks).", safe_path, #hunks),
      })
    end,
    on_reject = function()
      finish({
        ok = true,
        approved = false,
        path = safe_path,
        bufnr = bufnr,
        content = string.format("User rejected proposed edit for %s.", safe_path),
      })
    end,
  })

  if not session then
    finish({ ok = false, error = "Unable to open diff preview session" })
  elseif type(ctx.on_diff_session) == "function" then
    ctx.on_diff_session(session)
  end
end

return M

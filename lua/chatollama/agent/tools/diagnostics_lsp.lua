local policy = require("chatollama.agent.policy")
local lsp = require("chatollama.context.lsp")

local M = {}

local MAX_DIAGNOSTICS = 25

M.name = "diagnostics_lsp"
M.level = policy.LEVELS.READ_ONLY
M.schema = {
  type = "function",
  ["function"] = {
    name = "diagnostics_lsp",
    description = "Read Neovim LSP diagnostics from vim.diagnostic.get() (max 25 diagnostics).",
    parameters = {
      type = "object",
      properties = {
        path = { type = "string", description = "Optional workspace file path to filter diagnostics" },
        severity = {
          type = "string",
          enum = { "error", "warn", "info", "hint" },
          description = "Optional severity filter",
        },
      },
    },
  },
}

---@param safe_path string
---@return integer?
local function find_bufnr_for_path(safe_path)
  local target_real = vim.uv.fs_realpath(safe_path) or safe_path
  for _, bufnr in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_loaded(bufnr) then
      local name = vim.api.nvim_buf_get_name(bufnr)
      if name ~= "" then
        local b_real = vim.uv.fs_realpath(name) or vim.fs.normalize(name)
        if b_real == target_real then
          return bufnr
        end
      end
    end
  end
  return nil
end

---@param args? table
---@param ctx? table
---@param cb fun(res: table)
function M.run(args, ctx, cb)
  args = args or {}
  ctx = ctx or {}

  local bufnr = nil
  if type(args.path) == "string" and vim.trim(args.path) ~= "" then
    local root = policy.get_workspace_root(ctx)
    local safe_path, err = policy.resolve_safe_path(args.path, root)
    if not safe_path then
      cb({ ok = false, error = err })
      return
    end
    bufnr = find_bufnr_for_path(safe_path)
    if not bufnr then
      cb({
        ok = true,
        items = {},
        total = 0,
        truncated = false,
        content = "No diagnostics found (buffer not loaded).",
      })
      return
    end
  end

  local res = lsp.get_diagnostics({
    bufnr = bufnr,
    severity = args.severity,
    limit = MAX_DIAGNOSTICS,
  })

  cb({
    ok = true,
    items = res.items,
    total = res.total,
    truncated = res.truncated,
    content = res.formatted,
  })
end

return M

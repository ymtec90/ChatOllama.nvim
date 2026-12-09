local policy = require("chatollama.agent.policy")

local M = {}

local MAX_LINES = 150
local MAX_BYTES = 6144

M.name = "read_file"
M.level = policy.LEVELS.READ_ONLY
M.schema = {
  type = "function",
  ["function"] = {
    name = "read_file",
    description = "Read up to 150 lines (max 6 KB) of a workspace file with line numbers.",
    parameters = {
      type = "object",
      properties = {
        path = { type = "string", description = "Path relative to workspace root" },
        start_line = { type = "integer", description = "1-based start line (default 1)" },
        end_line = { type = "integer", description = "1-based end line (capped at start_line + 149)" },
      },
      required = { "path" },
    },
  },
}

---@param args? table
---@param ctx? table
---@param cb fun(res: table)
function M.run(args, ctx, cb)
  args = args or {}
  ctx = ctx or {}

  local root = policy.get_workspace_root(ctx)
  local safe_path, err = policy.resolve_safe_path(args.path, root)
  if not safe_path then
    cb({ ok = false, error = err })
    return
  end

  local stat = vim.uv.fs_stat(safe_path)
  if stat and stat.type == "directory" then
    cb({ ok = false, error = string.format("Path '%s' is a directory", tostring(args.path)) })
    return
  end

  local fd, open_err = io.open(safe_path, "r")
  if not fd then
    cb({ ok = false, error = string.format("Unable to open '%s': %s", tostring(args.path), tostring(open_err)) })
    return
  end

  local start_line = math.max(1, math.floor(tonumber(args.start_line) or 1))
  local req_end = args.end_line and math.floor(tonumber(args.end_line) or start_line) or (start_line + MAX_LINES - 1)
  local end_line = math.max(start_line, math.min(req_end, start_line + MAX_LINES - 1))

  local collected = {}
  local bytes = 0
  local total_lines = 0
  local truncated = false
  local last_read = start_line - 1

  for line in fd:lines() do
    total_lines = total_lines + 1
    if total_lines >= start_line and total_lines <= end_line and not truncated then
      local formatted = string.format("%d: %s", total_lines, line)
      local next_bytes = bytes + #formatted + (#collected > 0 and 1 or 0)
      if next_bytes > MAX_BYTES and #collected > 0 then
        truncated = true
      elseif next_bytes > MAX_BYTES then
        table.insert(collected, formatted:sub(1, MAX_BYTES))
        bytes = MAX_BYTES
        last_read = total_lines
        truncated = true
      else
        table.insert(collected, formatted)
        bytes = next_bytes
        last_read = total_lines
      end
    end
  end
  fd:close()

  if last_read < total_lines then
    truncated = true
  end

  cb({
    ok = true,
    path = safe_path,
    start_line = start_line,
    end_line = last_read,
    total_lines = total_lines,
    truncated = truncated,
    next_start_line = truncated and (last_read + 1) or nil,
    content = table.concat(collected, "\n"),
  })
end

return M

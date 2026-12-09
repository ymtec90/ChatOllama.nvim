local policy = require("chatollama.agent.policy")

local M = {}

local MAX_MATCHES = 30

M.name = "search_grep"
M.level = policy.LEVELS.READ_ONLY
M.schema = {
  type = "function",
  ["function"] = {
    name = "search_grep",
    description = "Search workspace files with ripgrep/grep (max 30 matches, respects .gitignore).",
    parameters = {
      type = "object",
      properties = {
        pattern = { type = "string", description = "Search text or regex pattern" },
        glob = { type = "string", description = "Optional file glob filter (e.g. *.lua)" },
        path = { type = "string", description = "Subdirectory or file within workspace (default '.')" },
      },
      required = { "pattern" },
    },
  },
}

---@param args? table
---@param ctx? table
---@param cb fun(res: table)
function M.run(args, ctx, cb)
  args = args or {}
  ctx = ctx or {}

  if type(args.pattern) ~= "string" or vim.trim(args.pattern) == "" then
    cb({ ok = false, error = "Parameter 'pattern' must be a non-empty string" })
    return
  end

  local root = policy.get_workspace_root(ctx)
  local safe_target, err = policy.resolve_safe_path(args.path or ".", root)
  if not safe_target then
    cb({ ok = false, error = err })
    return
  end

  local use_rg = ctx.use_rg
  if use_rg == nil then
    use_rg = vim.fn.executable("rg") == 1
  end

  local cmd
  if use_rg then
    cmd = { "rg", "--vimgrep", "--no-heading", "--smart-case", "--max-count", tostring(MAX_MATCHES + 1) }
    if type(args.glob) == "string" and vim.trim(args.glob) ~= "" then
      table.insert(cmd, "--glob")
      table.insert(cmd, vim.trim(args.glob))
    end
    table.insert(cmd, "--")
    table.insert(cmd, args.pattern)
    table.insert(cmd, safe_target)
  else
    cmd = { "grep", "-rnI", "-m", tostring(MAX_MATCHES + 1), "--exclude-dir=.git", "--exclude-dir=node_modules" }
    if type(args.glob) == "string" and vim.trim(args.glob) ~= "" then
      table.insert(cmd, "--include=" .. vim.trim(args.glob))
    end
    table.insert(cmd, "--")
    table.insert(cmd, args.pattern)
    table.insert(cmd, safe_target)
  end

  vim.system(cmd, { text = true, timeout = 10000 }, function(res)
    vim.schedule(function()
      -- grep/rg return exit code 1 when no matches are found
      if res.code ~= 0 and res.code ~= 1 then
        local msg = res.stderr and vim.trim(res.stderr) or ""
        cb({
          ok = false,
          error = msg ~= "" and msg or string.format("search_grep exited with code %d", res.code),
        })
        return
      end

      local raw_lines = vim.split(res.stdout or "", "\n", { plain = true, trimempty = true })
      local total = #raw_lines
      local truncated = total > MAX_MATCHES
      local matches = truncated and vim.list_slice(raw_lines, 1, MAX_MATCHES) or raw_lines

      cb({
        ok = true,
        matches = matches,
        count = #matches,
        truncated = truncated,
        content = #matches > 0 and table.concat(matches, "\n") or "No matches found.",
      })
    end)
  end)
end

return M

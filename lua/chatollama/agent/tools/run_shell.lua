local policy = require("chatollama.agent.policy")
local budget = require("chatollama.context.budget")

local M = {}

local DEFAULT_TIMEOUT_MS = 15000
local MAX_OUTPUT_BYTES = 4096

M.name = "run_shell"
M.level = policy.LEVELS.SHELL_EXEC
M.schema = {
  type = "function",
  ["function"] = {
    name = "run_shell",
    description = "Execute a shell command in workspace cwd (requires explicit user confirmation, max 4 KB output).",
    parameters = {
      type = "object",
      properties = {
        command = { type = "string", description = "Shell command to run" },
        cwd = { type = "string", description = "Working directory inside workspace (default '.')" },
      },
      required = { "command" },
    },
  },
}

---@param args? table
---@param ctx? table
---@param cb fun(res: table)
function M.run(args, ctx, cb)
  args = args or {}
  ctx = ctx or {}

  local eval = policy.evaluate("run_shell", args, ctx)
  if not eval.allowed then
    cb({ ok = false, blocked = true, error = eval.reason })
    return
  end

  local command = vim.trim(args.command)
  local safe_cwd = assert(eval.resolved_path, "resolved_cwd missing for run_shell")
  local timeout_ms = (ctx and ctx.timeout_ms) or DEFAULT_TIMEOUT_MS

  local function execute()
    vim.system({ "sh", "-c", command }, {
      cwd = safe_cwd,
      text = true,
      timeout = timeout_ms,
    }, function(res)
      vim.schedule(function()
        local combined_parts = {}
        if type(res.stdout) == "string" and res.stdout ~= "" then
          table.insert(combined_parts, res.stdout)
        end
        if type(res.stderr) == "string" and res.stderr ~= "" then
          table.insert(combined_parts, "[stderr]\n" .. res.stderr)
        end
        local raw = table.concat(combined_parts, "\n")
        local clipped, was_trunc = budget.truncate_head_tail(raw, MAX_OUTPUT_BYTES)

        cb({
          ok = res.code == 0,
          code = res.code,
          cwd = safe_cwd,
          truncated = was_trunc,
          content = clipped ~= "" and clipped or string.format("(exit code %d, empty output)", res.code),
          error = res.code ~= 0 and string.format("Command exited with code %d", res.code) or nil,
        })
      end)
    end)
  end

  if eval.action == "allow" then
    execute()
    return
  end

  local confirm_fn = ctx.confirm_shell or policy.confirm_shell
  confirm_fn(command, safe_cwd, function(approved)
    if not approved then
      cb({
        ok = true,
        approved = false,
        rejected = true,
        content = string.format("User denied execution of `%s`.", command),
      })
      return
    end
    execute()
  end)
end

return M

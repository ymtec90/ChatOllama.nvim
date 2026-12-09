local Config = require("chatollama.config")

local M = {}

M.LEVELS = {
  READ_ONLY = 1,
  BUFFER_WRITE = 2,
  SHELL_EXEC = 3,
}

M.TOOL_LEVELS = {
  read_file = M.LEVELS.READ_ONLY,
  search_grep = M.LEVELS.READ_ONLY,
  list_files = M.LEVELS.READ_ONLY,
  diagnostics_lsp = M.LEVELS.READ_ONLY,
  edit_buffer_diff = M.LEVELS.BUFFER_WRITE,
  run_shell = M.LEVELS.SHELL_EXEC,
}

M.DEFAULT_DENYLIST = {
  { name = "rm -rf", pattern = "%f[%w]rm%s+[^%s]*%-r[^%s]*f" },
  { name = "rm -fr", pattern = "%f[%w]rm%s+[^%s]*%-f[^%s]*r" },
  { name = "rm -r -f", pattern = "%f[%w]rm%s+.*%-r%s+.*%-f" },
  { name = "rm -f -r", pattern = "%f[%w]rm%s+.*%-f%s+.*%-r" },
  { name = "rm --recursive", pattern = "%f[%w]rm%s+.*%-%-recursive" },
  { name = "sudo", pattern = "%f[%w]sudo%f[%W]" },
  { name = "mkfs", pattern = "%f[%w]mkfs" },
  { name = "dd if=", pattern = "%f[%w]dd%s+if=" },
  { name = "pipe to sh", pattern = "|%s*[%w/%._-]*%f[%w]sh%f[%W]" },
  { name = "pipe to bash", pattern = "|%s*[%w/%._-]*%f[%w]bash%f[%W]" },
  { name = "pipe to zsh", pattern = "|%s*[%w/%._-]*%f[%w]zsh%f[%W]" },
  { name = "pipe to dash", pattern = "|%s*[%w/%._-]*%f[%w]dash%f[%W]" },
  { name = "pipe to fish", pattern = "|%s*[%w/%._-]*%f[%w]fish%f[%W]" },
  { name = "fork bomb", pattern = ":%(%)" },
  { name = "shutdown", pattern = "%f[%w]shutdown%f[%W]" },
  { name = "reboot", pattern = "%f[%w]reboot%f[%W]" },
  { name = "halt", pattern = "%f[%w]halt%f[%W]" },
  { name = "poweroff", pattern = "%f[%w]poweroff%f[%W]" },
}

---@param path string
---@return string
local function normalize_path(path)
  local norm = vim.fs.normalize(path)
  if #norm > 1 then
    norm = norm:gsub("/+$", "")
  end
  return norm
end

---@param path string
---@return string
local function resolve_realpath_best_effort(path)
  local norm = normalize_path(path)
  local real = vim.uv.fs_realpath(norm)
  if real then
    return normalize_path(real)
  end

  -- Walk up to nearest existing parent to defeat symlink traversal on new/nonexistent files
  local tail_parts = {}
  local probe = norm
  while probe ~= "" and probe ~= "/" do
    local base = vim.fs.basename(probe)
    local parent = vim.fs.dirname(probe)
    if not parent or parent == probe then
      break
    end
    table.insert(tail_parts, 1, base)
    local parent_real = vim.uv.fs_realpath(parent)
    if parent_real then
      local joined = normalize_path(parent_real) .. "/" .. table.concat(tail_parts, "/")
      return normalize_path(joined)
    end
    probe = parent
  end

  return norm
end

---@param root string
---@param target string
---@return boolean
local function is_within_root(root, target)
  if root == "/" then
    return target:sub(1, 1) == "/"
  end
  if target == root then
    return true
  end
  return vim.startswith(target, root .. "/")
end

---@param opts? table
---@return string
function M.get_workspace_root(opts)
  local raw = (opts and opts.workspace_root) or vim.fn.getcwd()
  return resolve_realpath_best_effort(raw)
end

---@param path? string
---@param workspace_root? string
---@return string?, string?
function M.resolve_safe_path(path, workspace_root)
  if type(path) ~= "string" or vim.trim(path) == "" then
    return nil, "Path must be a non-empty string"
  end

  local root = resolve_realpath_best_effort(workspace_root or vim.fn.getcwd())
  local trimmed = vim.trim(path)

  -- Reject obvious control chars or null bytes
  if trimmed:find("%z") then
    return nil, "Invalid null byte in path"
  end

  local candidate = trimmed
  if not vim.startswith(trimmed, "/") and not trimmed:match("^%a:[/\\]") then
    candidate = root .. "/" .. trimmed
  end

  local normalized = normalize_path(candidate)
  if not is_within_root(root, normalized) then
    return nil, string.format("Path '%s' escapes workspace root '%s'", path, root)
  end

  local real_target = resolve_realpath_best_effort(normalized)
  if not is_within_root(root, real_target) then
    return nil, string.format("Path '%s' resolves outside workspace root '%s'", path, root)
  end

  return real_target, nil
end

---@param command string
---@return boolean
local function has_shell_metacharacters(command)
  if command:find("[\r\n]") then
    return true
  end
  if command:find("[;|`><&%(%){}\\$]") then
    return true
  end
  return false
end

---@param rest string
---@return boolean
local function has_unsafe_allowlist_args(rest)
  for token in rest:gmatch("%S+") do
    local cleaned = token:gsub("^['\"]", ""):gsub("['\"]$", "")
    local lower = cleaned:lower()
    if
      lower == "-o"
      or lower:match("^%-%-output")
      or lower:match("^%-%-ext%-diff")
      or lower:match("^%-%-textconv")
      or lower:match("^%-%-no%-index")
      or cleaned == "-c"
      or lower:match("^%-%-exec%-path")
      or lower:match("^%-%-git%-dir")
      or lower:match("^%-%-work%-tree")
      or lower:match("^%-%-upload%-pack")
      or cleaned == ".."
      or vim.startswith(cleaned, "../")
      or cleaned:find("/../", 1, true)
      or vim.endswith(cleaned, "/..")
      or vim.startswith(cleaned, "/")
    then
      return true
    end
  end
  return false
end

---@param command? string
---@param cfg? table
---@return { decision: "allow"|"confirm"|"deny", reason: string }
function M.check_shell_command(command, cfg)
  if type(command) ~= "string" or vim.trim(command) == "" then
    return { decision = "deny", reason = "Command must be a non-empty string" }
  end

  local cmd = vim.trim(command)
  local lower = cmd:lower()

  for _, rule in ipairs(M.DEFAULT_DENYLIST) do
    if lower:match(rule.pattern) then
      return { decision = "deny", reason = string.format("Blocked by default denylist (%s)", rule.name) }
    end
  end

  local shell_policy = (cfg and cfg.agent and cfg.agent.shell_policy)
    or (Config.options.agent and Config.options.agent.shell_policy)
    or {}

  for _, entry in ipairs(shell_policy.denylist or {}) do
    if type(entry) == "string" and entry ~= "" and lower:find(entry:lower(), 1, true) then
      return { decision = "deny", reason = string.format("Blocked by configured denylist ('%s')", entry) }
    end
  end

  if not has_shell_metacharacters(cmd) then
    for _, allowed in ipairs(shell_policy.allowlist or {}) do
      if type(allowed) == "string" and allowed ~= "" then
        local trimmed_allow = vim.trim(allowed)
        if cmd == trimmed_allow then
          return { decision = "allow", reason = string.format("Matched allowlist ('%s')", trimmed_allow) }
        elseif vim.startswith(cmd, trimmed_allow .. " ") then
          local rest = cmd:sub(#trimmed_allow + 2)
          if not has_unsafe_allowlist_args(rest) then
            return { decision = "allow", reason = string.format("Matched allowlist ('%s')", trimmed_allow) }
          end
        end
      end
    end
  end

  return { decision = "confirm", reason = "Requires explicit user confirmation" }
end

---@param command string
---@param cwd string
---@param on_decision fun(approved: boolean)
function M.confirm_shell(command, cwd, on_decision)
  local picker = require("chatollama.ui.picker")
  picker.select({ "Allow once", "Deny" }, {
    prompt = string.format("Run shell `%s` (cwd: %s)?", command, cwd),
  }, function(choice)
    on_decision(choice == "Allow once")
  end)
end

---@param tool_name string
---@param args? table
---@param opts? { workspace_root?: string, config?: table }
---@return { allowed: boolean, action: "allow"|"confirm_diff"|"confirm_shell"|"deny", level?: integer, reason?: string, resolved_path?: string }
function M.evaluate(tool_name, args, opts)
  opts = opts or {}
  args = args or {}

  local level = M.TOOL_LEVELS[tool_name]
  if not level then
    return {
      allowed = false,
      action = "deny",
      reason = string.format("Tool '%s' is not in the closed MVP toolset", tostring(tool_name)),
    }
  end

  local root = M.get_workspace_root(opts)

  if tool_name == "read_file" or tool_name == "edit_buffer_diff" then
    local safe_path, err = M.resolve_safe_path(args.path, root)
    if not safe_path then
      return { allowed = false, action = "deny", level = level, reason = err }
    end
    return {
      allowed = true,
      action = level == M.LEVELS.BUFFER_WRITE and "confirm_diff" or "allow",
      level = level,
      resolved_path = safe_path,
    }
  end

  if tool_name == "search_grep" or tool_name == "list_files" then
    local target = args.path or "."
    local safe_path, err = M.resolve_safe_path(target, root)
    if not safe_path then
      return { allowed = false, action = "deny", level = level, reason = err }
    end
    return {
      allowed = true,
      action = "allow",
      level = level,
      resolved_path = safe_path,
    }
  end

  if tool_name == "diagnostics_lsp" then
    if type(args.path) == "string" and vim.trim(args.path) ~= "" then
      local safe_path, err = M.resolve_safe_path(args.path, root)
      if not safe_path then
        return { allowed = false, action = "deny", level = level, reason = err }
      end
      return { allowed = true, action = "allow", level = level, resolved_path = safe_path }
    end
    return { allowed = true, action = "allow", level = level, resolved_path = root }
  end

  if tool_name == "run_shell" then
    local safe_cwd, cwd_err = M.resolve_safe_path(args.cwd or ".", root)
    if not safe_cwd then
      return { allowed = false, action = "deny", level = level, reason = cwd_err }
    end
    local check = M.check_shell_command(args.command, opts.config)
    if check.decision == "deny" then
      return { allowed = false, action = "deny", level = level, reason = check.reason, resolved_path = safe_cwd }
    elseif check.decision == "allow" then
      return { allowed = true, action = "allow", level = level, reason = check.reason, resolved_path = safe_cwd }
    end
    return {
      allowed = true,
      action = "confirm_shell",
      level = level,
      reason = check.reason,
      resolved_path = safe_cwd,
    }
  end

  return { allowed = false, action = "deny", reason = "Unhandled tool policy" }
end

return M

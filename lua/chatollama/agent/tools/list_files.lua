local policy = require("chatollama.agent.policy")

local M = {}

local MAX_ENTRIES = 80
local MAX_DEPTH = 3

local IGNORED_NAMES = {
  [".git"] = true,
  node_modules = true,
  [".DS_Store"] = true,
  [".tests"] = true,
  ["Icon\r"] = true,
  Icon = true,
}

M.name = "list_files"
M.level = policy.LEVELS.READ_ONLY
M.schema = {
  type = "function",
  ["function"] = {
    name = "list_files",
    description = "List workspace files/directories (depth <= 3, max 80 entries, ignores .git/node_modules).",
    parameters = {
      type = "object",
      properties = {
        path = { type = "string", description = "Subdirectory within workspace (default '.')" },
        depth = { type = "integer", description = "Max traversal depth (1..3, default 2)" },
      },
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
  local safe_dir, err = policy.resolve_safe_path(args.path or ".", root)
  if not safe_dir then
    cb({ ok = false, error = err })
    return
  end

  local stat = vim.uv.fs_stat(safe_dir)
  if not stat or stat.type ~= "directory" then
    cb({ ok = false, error = string.format("Path '%s' is not a directory", tostring(args.path or ".")) })
    return
  end

  local max_depth = math.max(1, math.min(MAX_DEPTH, math.floor(tonumber(args.depth) or 2)))
  local entries = {}
  local truncated = false

  ---@param dir string
  ---@param rel_prefix string
  ---@param depth integer
  local function walk(dir, rel_prefix, depth)
    if depth > max_depth or truncated then
      return
    end

    local handle = vim.uv.fs_scandir(dir)
    if not handle then
      return
    end

    local children = {}
    while true do
      local name, typ = vim.uv.fs_scandir_next(handle)
      if not name then
        break
      end
      if not IGNORED_NAMES[name] then
        table.insert(children, { name = name, typ = typ })
      end
    end

    table.sort(children, function(a, b)
      return a.name < b.name
    end)

    for _, child in ipairs(children) do
      if #entries >= MAX_ENTRIES then
        truncated = true
        return
      end
      local rel = rel_prefix == "" and child.name or (rel_prefix .. "/" .. child.name)
      local is_dir = child.typ == "directory"
      table.insert(entries, is_dir and (rel .. "/") or rel)
      if is_dir and depth < max_depth then
        walk(dir .. "/" .. child.name, rel, depth + 1)
      end
      if truncated then
        return
      end
    end
  end

  walk(safe_dir, "", 1)

  cb({
    ok = true,
    path = safe_dir,
    depth = max_depth,
    entries = entries,
    count = #entries,
    truncated = truncated,
    content = #entries > 0 and table.concat(entries, "\n") or "(empty directory)",
  })
end

return M

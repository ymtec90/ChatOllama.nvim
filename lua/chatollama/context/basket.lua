local Config = require("chatollama.config")
local policy = require("chatollama.agent.policy")
local budget = require("chatollama.context.budget")

local M = {}

---@type table<string, string[]>
local store = {}

---@param opts? table
---@return string
local function get_root(opts)
  return policy.get_workspace_root(opts)
end

---@param root string
---@return string[]
local function ensure_list(root)
  if not store[root] then
    store[root] = {}
  end
  return store[root]
end

---@param filepath string
---@param root string
---@return string
local function to_rel(filepath, root)
  if vim.startswith(filepath, root .. "/") then
    return filepath:sub(#root + 2)
  end
  return vim.fn.fnamemodify(filepath, ":.")
end

---@param filepath string
---@return { lines: integer, bytes: integer, size_str: string, est_tokens: integer, binary: boolean }
function M.get_file_stats(filepath)
  local stat = vim.uv.fs_stat(filepath)
  if not stat or stat.type ~= "file" then
    return { lines = 0, bytes = 0, size_str = "0 B", est_tokens = 0, binary = false }
  end

  local bytes = stat.size or 0
  local size_str = bytes >= 1024 and string.format("%.1f KB", bytes / 1024) or (bytes .. " B")

  local fd = io.open(filepath, "rb")
  if not fd then
    return { lines = 0, bytes = bytes, size_str = size_str, est_tokens = 0, binary = false }
  end

  local probe = fd:read(1024) or ""
  if probe:find("%z", 1, false) then
    fd:close()
    return { lines = 0, bytes = bytes, size_str = size_str, est_tokens = 0, binary = true }
  end
  fd:seek("set", 0)
  local content = fd:read("*a") or ""
  fd:close()

  local lines = 0
  if content ~= "" then
    for _ in content:gmatch("[^\n]*\n?") do
      lines = lines + 1
    end
    -- Remove extra empty match at EOF when content ends cleanly
    if lines > 0 and content:sub(-1) == "\n" then
      lines = lines - 1
    end
  end

  return {
    lines = lines,
    bytes = bytes,
    size_str = size_str,
    est_tokens = budget.estimate_tokens(content),
    binary = false,
  }
end

---@param path? string
---@param opts? { workspace_root?: string }
---@return boolean, string|table
function M.add(path, opts)
  local root = get_root(opts)
  local safe_path, err = policy.resolve_safe_path(path, root)
  if not safe_path then
    return false, err or "Invalid path"
  end

  local stat = vim.uv.fs_stat(safe_path)
  if not stat or stat.type ~= "file" then
    return false, string.format("File not found on disk: '%s'", tostring(path))
  end

  local list = ensure_list(root)
  for _, existing in ipairs(list) do
    if existing == safe_path then
      return false, string.format("Already in basket: %s", to_rel(safe_path, root))
    end
  end

  local cfg = Config.options or {}
  local max_files = (cfg.basket and tonumber(cfg.basket.max_files)) or 8
  if #list >= max_files then
    return false, string.format("Basket limit reached (%d files max for active preset)", max_files)
  end

  table.insert(list, safe_path)
  return true,
    {
      path = safe_path,
      rel_path = to_rel(safe_path, root),
      stats = M.get_file_stats(safe_path),
    }
end

---@param opts? { bufnr?: integer, workspace_root?: string }
---@return boolean, string|table
function M.add_current_buffer(opts)
  opts = opts or {}
  local bufnr = opts.bufnr or vim.api.nvim_get_current_buf()
  if not vim.api.nvim_buf_is_valid(bufnr) then
    return false, "Invalid buffer"
  end
  local name = vim.api.nvim_buf_get_name(bufnr)
  if not name or vim.trim(name) == "" then
    return false, "Current buffer is not backed by a saved file"
  end
  return M.add(name, opts)
end

---@param path string
---@param opts? { workspace_root?: string }
---@return boolean
function M.remove(path, opts)
  local root = get_root(opts)
  local list = ensure_list(root)
  local safe_path = select(1, policy.resolve_safe_path(path, root)) or path
  for idx, existing in ipairs(list) do
    if existing == safe_path or to_rel(existing, root) == path then
      table.remove(list, idx)
      return true
    end
  end
  return false
end

---@param paths string[]
---@param opts? { workspace_root?: string }
---@return string[]
function M.set_files(paths, opts)
  local root = get_root(opts)
  local cfg = Config.options or {}
  local max_files = (cfg.basket and tonumber(cfg.basket.max_files)) or 8
  local next_list = {}
  local seen = {}

  for _, p in ipairs(paths or {}) do
    if #next_list >= max_files then
      break
    end
    if type(p) == "string" and vim.trim(p) ~= "" then
      local safe_path = select(1, policy.resolve_safe_path(p, root))
      if safe_path and not seen[safe_path] then
        local stat = vim.uv.fs_stat(safe_path)
        if stat and stat.type == "file" then
          seen[safe_path] = true
          table.insert(next_list, safe_path)
        end
      end
    end
  end

  store[root] = next_list
  return vim.deepcopy(next_list)
end

---@param opts? { workspace_root?: string, all?: boolean }
function M.clear(opts)
  if opts and opts.all then
    store = {}
    return
  end
  local root = get_root(opts)
  store[root] = {}
end

---@param opts? { workspace_root?: string }
---@return string[]
function M.paths(opts)
  local root = get_root(opts)
  return vim.deepcopy(ensure_list(root))
end

---@param opts? { workspace_root?: string }
---@return integer
function M.count(opts)
  local root = get_root(opts)
  return #ensure_list(root)
end

---@param opts? { workspace_root?: string }
---@return { path: string, rel_path: string, stats: table }[]
function M.list(opts)
  local root = get_root(opts)
  local out = {}
  for _, filepath in ipairs(ensure_list(root)) do
    table.insert(out, {
      path = filepath,
      rel_path = to_rel(filepath, root),
      stats = M.get_file_stats(filepath),
    })
  end
  return out
end

---@param opts? { workspace_root?: string }
---@return { count: integer, total_lines: integer, total_bytes: integer, total_tokens: integer, context_budget_tokens: integer, over_budget: boolean }
function M.budget_summary(opts)
  local items = M.list(opts)
  local total_lines = 0
  local total_bytes = 0
  local total_tokens = 0
  for _, item in ipairs(items) do
    total_lines = total_lines + (item.stats.lines or 0)
    total_bytes = total_bytes + (item.stats.bytes or 0)
    total_tokens = total_tokens + (item.stats.est_tokens or 0)
  end

  local cfg = Config.options or {}
  local inf = cfg.inference or {}
  local alloc = budget.allocate(inf.num_ctx, inf.max_output_tokens)

  return {
    count = #items,
    total_lines = total_lines,
    total_bytes = total_bytes,
    total_tokens = total_tokens,
    context_budget_tokens = alloc.context,
    over_budget = total_tokens > alloc.context,
  }
end

---@param opts? { workspace_root?: string, max_lines_per_file?: integer }
---@return { label: string, content: string }[]
function M.build_context_blocks(opts)
  opts = opts or {}
  local root = get_root(opts)
  local cfg = Config.options or {}
  local max_lines =
    math.max(1, math.floor(tonumber(opts.max_lines_per_file or (cfg.basket and cfg.basket.max_lines_per_file)) or 150))
  local blocks = {}

  for _, filepath in ipairs(ensure_list(root)) do
    local rel = to_rel(filepath, root)
    local stats = M.get_file_stats(filepath)
    if stats.binary then
      table.insert(blocks, {
        label = "@basket:" .. rel,
        content = string.format("[binary file omitted: %s (%s)]", rel, stats.size_str),
      })
    else
      local fd = io.open(filepath, "r")
      if fd then
        local lines = {}
        local count = 0
        for line in fd:lines() do
          count = count + 1
          if count > max_lines then
            table.insert(lines, "...[truncated]")
            break
          end
          table.insert(lines, line)
        end
        fd:close()
        local ext = vim.fn.fnamemodify(filepath, ":e")
        table.insert(blocks, {
          label = "@basket:" .. rel,
          content = string.format("```%s\n%s\n```", ext or "", table.concat(lines, "\n")),
        })
      end
    end
  end

  return blocks
end

return M

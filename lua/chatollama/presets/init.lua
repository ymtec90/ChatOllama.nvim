local edge_8gb = require("chatollama.presets.edge_8gb")
local balanced_16gb = require("chatollama.presets.balanced_16gb")

local M = {}

local PRESET_MODULES = {
  edge_8gb = edge_8gb,
  balanced_16gb = balanced_16gb,
}

local ALIAS_MAP = {
  edge_8gb = "edge_8gb",
  hackintosh_i5_7300u_8gb = "edge_8gb",
  balanced_16gb = "balanced_16gb",
  custom = "custom",
}

---@return integer
function M.detect_physical_cores()
  local uname = vim.uv.os_uname()
  local sysname = uname and uname.sysname or ""

  if sysname == "Darwin" then
    local ok, res = pcall(function()
      return vim.system({ "sysctl", "-n", "hw.physicalcpu" }, { text = true, timeout = 2000 }):wait()
    end)
    if ok and res and res.code == 0 and res.stdout then
      local n = tonumber(vim.trim(res.stdout))
      if n and n >= 1 then
        return math.floor(n)
      end
    end
  elseif sysname == "Linux" then
    local fd = io.open("/proc/cpuinfo", "r")
    if fd then
      local seen_cores = {}
      local fallback_count = 0
      local current_phys = "0"
      for line in fd:lines() do
        local phys = line:match("^physical id%s*:%s*(%d+)")
        if phys then
          current_phys = phys
        end
        local core = line:match("^core id%s*:%s*(%d+)")
        if core then
          seen_cores[current_phys .. ":" .. core] = true
        elseif line:match("^processor%s*:") then
          fallback_count = fallback_count + 1
        end
      end
      fd:close()
      local unique_count = vim.tbl_count(seen_cores)
      if unique_count >= 1 then
        return unique_count
      end
      if fallback_count >= 1 then
        return math.max(1, math.floor(fallback_count / 2))
      end
    end
  end

  local logical = vim.uv.available_parallelism and vim.uv.available_parallelism() or 4
  return math.max(2, math.floor(logical / 2))
end

---@param name? string
---@return string?, string?
function M.resolve_name(name)
  if name == nil or name == "" then
    return "edge_8gb", nil
  end
  local canonical = ALIAS_MAP[name]
  if not canonical then
    return nil,
      string.format(
        "Unknown preset '%s'. Valid presets: edge_8gb (alias hackintosh_i5_7300u_8gb), balanced_16gb, custom",
        tostring(name)
      )
  end
  return canonical, nil
end

---@param name? string
---@param opts? ChatOllamaPresetOpts
---@return table
function M.get(name, opts)
  local canonical, err = M.resolve_name(name)
  if not canonical then
    error(err)
  end

  if canonical == "custom" then
    return { preset = "custom" }
  end

  local mod = PRESET_MODULES[canonical]
  local build_opts = vim.deepcopy(opts or {})
  if canonical == "balanced_16gb" and not build_opts.physical_cores then
    build_opts.physical_cores = M.detect_physical_cores()
  end

  return vim.deepcopy(mod.build(build_opts))
end

---@return { name: string, aliases: string[], description: string }[]
function M.list()
  return {
    {
      name = "balanced_16gb",
      aliases = balanced_16gb.aliases,
      description = balanced_16gb.description,
    },
    {
      name = "custom",
      aliases = {},
      description = "User-defined custom configuration",
    },
    {
      name = "edge_8gb",
      aliases = edge_8gb.aliases,
      description = edge_8gb.description,
    },
  }
end

return M

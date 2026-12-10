local Config = require("chatollama.config")
local presets = require("chatollama.presets")
local providers = require("chatollama.providers")
local decision = require("chatollama.providers.decision")
local ollama = require("chatollama.providers.ollama")

local M = {}

local RECOMMENDED_EDGE_ENV = {
  { key = "OLLAMA_KV_CACHE_TYPE", expected = "q8_0" },
  { key = "OLLAMA_FLASH_ATTENTION", expected = "1" },
  { key = "OLLAMA_MAX_LOADED_MODELS", expected = "1" },
  { key = "OLLAMA_NUM_PARALLEL", expected = "1" },
}

---@param cmd string[]
---@return string?
local function run_cmd_stdout(cmd)
  local ok, res = pcall(function()
    return vim.system(cmd, { text = true, timeout = 2000 }):wait()
  end)
  if ok and res and res.code == 0 and res.stdout then
    return res.stdout
  end
  return nil
end

---@param vm_stat_text string
---@return integer?
function M.parse_darwin_vm_stat(vm_stat_text)
  local page_size = tonumber(vm_stat_text:match("page size of (%d+) bytes")) or 4096
  local free_pages = tonumber(vm_stat_text:match("Pages free:%s*(%d+)")) or 0
  local inactive_pages = tonumber(vm_stat_text:match("Pages inactive:%s*(%d+)")) or 0
  local speculative_pages = tonumber(vm_stat_text:match("Pages speculative:%s*(%d+)")) or 0
  local available_bytes = (free_pages + inactive_pages + speculative_pages) * page_size
  return math.floor(available_bytes / (1024 * 1024))
end

---@param swap_text string
---@return number?
function M.parse_darwin_swap_mb(swap_text)
  local val, unit = swap_text:match("used%s*=%s*([%d%.]+)%s*([MGmg])")
  local num = tonumber(val)
  if not num then
    return nil
  end
  if unit:upper() == "G" then
    return math.floor(num * 1024 + 0.5)
  end
  return math.floor(num + 0.5)
end

---@return table
function M.collect_system_info()
  local uname = vim.uv.os_uname()
  local sysname = uname and uname.sysname or "Unknown"
  local info = {
    os = sysname,
    physical_cores = presets.detect_physical_cores(),
    logical_cores = vim.uv.available_parallelism and vim.uv.available_parallelism() or nil,
    total_ram_mb = nil,
    available_ram_mb = nil,
    swap_used_mb = nil,
  }

  if sysname == "Darwin" then
    local logi = run_cmd_stdout({ "sysctl", "-n", "hw.logicalcpu" })
    if logi and tonumber(vim.trim(logi)) then
      info.logical_cores = tonumber(vim.trim(logi))
    end
    local mem = run_cmd_stdout({ "sysctl", "-n", "hw.memsize" })
    local mem_bytes = mem and tonumber(vim.trim(mem)) or nil
    if mem_bytes then
      info.total_ram_mb = math.floor(mem_bytes / (1024 * 1024))
    end
    local vm_stat = run_cmd_stdout({ "vm_stat" })
    if vm_stat then
      info.available_ram_mb = M.parse_darwin_vm_stat(vm_stat)
    end
    local swap = run_cmd_stdout({ "sysctl", "-n", "vm.swapusage" })
    if swap then
      info.swap_used_mb = M.parse_darwin_swap_mb(swap)
    end
  elseif sysname == "Linux" then
    local fd = io.open("/proc/meminfo", "r")
    if fd then
      local content = fd:read("*a")
      fd:close()
      local total_kb = tonumber(content:match("MemTotal:%s*(%d+)"))
      local avail_kb = tonumber(content:match("MemAvailable:%s*(%d+)"))
      local swap_total_kb = tonumber(content:match("SwapTotal:%s*(%d+)"))
      local swap_free_kb = tonumber(content:match("SwapFree:%s*(%d+)"))
      if total_kb then
        info.total_ram_mb = math.floor(total_kb / 1024)
      end
      if avail_kb then
        info.available_ram_mb = math.floor(avail_kb / 1024)
      end
      if swap_total_kb and swap_free_kb then
        info.swap_used_mb = math.floor((swap_total_kb - swap_free_kb) / 1024)
      end
    end
  end

  return info
end

---@param models table[]
---@param name string
---@return table?
local function find_installed_model(models, name)
  for _, m in ipairs(models) do
    if m.name == name then
      return m
    end
  end
  for _, m in ipairs(models) do
    if m.name and m.name:match("^" .. vim.pesc(name) .. ":") then
      return m
    end
  end
  return nil
end

function M.check()
  if vim.tbl_isempty(Config.options) then
    Config.setup()
  end

  local cfg = Config.options
  local inf = cfg.inference or {}

  vim.health.start("ChatOllama.nvim (v2.2)")

  -- 1. Runtime & CLI dependencies
  if vim.fn.has("nvim-0.10") == 1 then
    vim.health.ok("Neovim >= 0.10.0")
  else
    vim.health.error("Neovim >= 0.10.0 is required")
  end

  if vim.fn.executable("curl") == 1 then
    vim.health.ok("curl found in PATH")
  else
    vim.health.error("curl not found in PATH (required for local provider HTTP transport)")
  end

  if vim.fn.executable("rg") == 1 then
    vim.health.ok("ripgrep (rg) found in PATH")
  else
    vim.health.warn("ripgrep (rg) not found in PATH; search_grep tool will fallback to grep")
  end

  if vim.fn.executable("git") == 1 then
    vim.health.ok("git found in PATH")
  else
    vim.health.info("git not found in PATH (optional)")
  end

  -- 2. Host Hardware & OS
  vim.health.start("Host Hardware & Preset Adherence")
  local sys_info = M.collect_system_info()
  vim.health.info(
    string.format(
      "Host: %s | CPUs: %s physical / %s logical | RAM: %s MB total (%s MB available) | Swap used: %s MB",
      tostring(sys_info.os),
      tostring(sys_info.physical_cores or "?"),
      tostring(sys_info.logical_cores or "?"),
      tostring(sys_info.total_ram_mb or "?"),
      tostring(sys_info.available_ram_mb or "?"),
      tostring(sys_info.swap_used_mb or "?")
    )
  )

  if sys_info.swap_used_mb and sys_info.swap_used_mb > 1024 then
    vim.health.warn(
      string.format(
        "High swap usage detected (%d MB); prefer single_active and smaller Q4 models",
        sys_info.swap_used_mb
      )
    )
  end

  vim.health.info(
    string.format(
      "Active preset: %s | memory_policy=%s | num_thread=%s | num_batch=%s | num_ctx=%s | ram_budget_mb=%s",
      tostring(cfg.preset),
      tostring(inf.memory_policy),
      tostring(inf.num_thread),
      tostring(inf.num_batch),
      tostring(inf.num_ctx),
      tostring(inf.ram_budget_mb)
    )
  )

  if sys_info.physical_cores and inf.num_thread and inf.num_thread > sys_info.physical_cores then
    vim.health.warn(
      string.format(
        "inference.num_thread (%d) exceeds physical cores (%d); may cause AVX2/L3 contention and 15W thermal throttling",
        inf.num_thread,
        sys_info.physical_cores
      )
    )
  else
    vim.health.ok("Thread count respects physical CPU core count")
  end

  if cfg.preset == "edge_8gb" then
    local missing_env = {}
    for _, spec in ipairs(RECOMMENDED_EDGE_ENV) do
      if vim.env[spec.key] ~= spec.expected then
        table.insert(missing_env, string.format("%s=%s", spec.key, spec.expected))
      end
    end
    if #missing_env == 0 then
      vim.health.ok("Recommended Ollama edge_8gb environment variables are set")
    else
      vim.health.warn(
        "Recommended Ollama edge_8gb env vars not detected in Neovim process: " .. table.concat(missing_env, ", "),
        { "Export them in your shell/launchctl environment before starting `ollama serve`" }
      )
    end
  end

  -- 3. Ollama Connectivity, Models & RAM Budget
  vim.health.start("Ollama Local Provider & Models")
  local base_url = (cfg.providers and cfg.providers.ollama and cfg.providers.ollama.base_url)
    or "http://127.0.0.1:11434"
  local tags_res = ollama.list_models_sync({ base_url = base_url })
  if not tags_res.ok then
    vim.health.error(string.format("Ollama unreachable at %s: %s", base_url, tostring(tags_res.error)))
    return
  end

  local installed = tags_res.models or {}
  vim.health.ok(string.format("Ollama reachable at %s (%d model(s) installed)", base_url, #installed))

  local dec_cfg = (cfg.providers and cfg.providers.decision) or {}
  local decision_healthy = false
  if dec_cfg.enabled == true then
    local dec_res = decision.health_sync({ base_url = dec_cfg.base_url })
    if dec_res.ok then
      decision_healthy = true
      vim.health.ok(
        string.format(
          "Decision provider (d1/encoder) reachable at %s",
          tostring(dec_cfg.base_url or "http://127.0.0.1:11435")
        )
      )
    else
      vim.health.warn(
        string.format("Decision provider enabled but unreachable: %s", tostring(dec_res.error)),
        { "Falling back to Level B/C deterministic Lua router" }
      )
    end
  else
    vim.health.info("Decision provider disabled (using deterministic Lua heuristic for Levels B/C)")
  end

  local fallback_level = providers.detect_fallback_level(cfg, installed, { decision_healthy = decision_healthy })
  vim.health.info("Liquid AI Fallback Level: " .. fallback_level)

  local roles = { "chat", "edit", "agent", "embed", "router" }
  for _, role in ipairs(roles) do
    local model_cfg = cfg.models and cfg.models[role]
    if model_cfg and model_cfg.model then
      if role == "router" and dec_cfg.enabled == true then
        if model_cfg.enabled ~= true then
          vim.health.info(string.format("Role 'router' disabled (%s)", model_cfg.model))
        elseif decision_healthy then
          vim.health.ok(string.format("Role 'router': %s via decision provider", model_cfg.model))
        else
          vim.health.info(string.format("Role 'router': %s (decision unreachable; fallback active)", model_cfg.model))
        end
      else
        local enabled = model_cfg.enabled ~= false
        local found = find_installed_model(installed, model_cfg.model)
        if found then
          local budget = providers.check_ram_budget(found.size_mb, cfg)
          if budget.ok then
            vim.health.ok(string.format("Role '%s': %s (%.1f MB)", role, found.name, found.size_mb or 0))
          else
            vim.health.warn(string.format("Role '%s' (%s): %s", role, found.name, budget.warning))
          end
        elseif enabled then
          vim.health.warn(string.format("Role '%s' model '%s' not found in Ollama /api/tags", role, model_cfg.model))
        else
          vim.health.info(string.format("Role '%s' disabled (%s not installed)", role, model_cfg.model))
        end
      end
    end
  end

  local ps_res = ollama.ps_sync({ base_url = base_url })
  if ps_res.ok then
    local running = ps_res.models or {}
    if #running == 0 then
      vim.health.info("No models currently resident in RAM (/api/ps)")
    else
      local total_resident_mb = 0
      local names = {}
      for _, r in ipairs(running) do
        total_resident_mb = total_resident_mb + (r.size_mb or 0)
        table.insert(names, string.format("%s (%.1f MB)", r.name, r.size_mb or 0))
      end
      vim.health.info("Resident models (/api/ps): " .. table.concat(names, ", "))
      if inf.memory_policy == "single_active" and #running > 1 then
        vim.health.warn(
          string.format("memory_policy='single_active' active, but %d models are currently resident", #running)
        )
      end
      local budget = providers.check_ram_budget(total_resident_mb, cfg)
      if not budget.ok then
        vim.health.warn("Resident models total: " .. budget.warning)
      end
    end
  else
    vim.health.warn("Could not query Ollama /api/ps: " .. tostring(ps_res.error))
  end

  -- 4. Project Memory, Basket & Extensions (v2.2)
  vim.health.start("Project Memory, Basket & Extensions")
  local mem_cfg = cfg.memory or {}
  local memory = require("chatollama.memory")
  local spath = memory.session_path()
  vim.health.info(
    string.format(
      "Project memory: enabled=%s | storage=%s | max_messages=%s | session_exists=%s (%s)",
      tostring(mem_cfg.enabled ~= false),
      tostring(mem_cfg.storage or "data"),
      tostring(mem_cfg.max_messages or 10),
      tostring(vim.fn.filereadable(spath) == 1),
      spath
    )
  )

  local pm_bridge = require("chatollama.integrations.pm_agent")
  local legacy_hist = pm_bridge.detect_legacy_history()
  if legacy_hist then
    vim.health.info(
      string.format(
        "Detected legacy .pm-agent-history.json at %s (import via :ChatOllama session import or auto-import)",
        legacy_hist
      )
    )
  end

  local pm_installed = pm_bridge.is_installed()
  local legacy_cmds = cfg.integrations
    and cfg.integrations.pm_agent
    and cfg.integrations.pm_agent.legacy_commands == true
  vim.health.info(
    string.format("pm-agent.nvim detected=%s | legacy :PM* aliases=%s", tostring(pm_installed), tostring(legacy_cmds))
  )

  local extensions = require("chatollama.extensions")
  local ext_names = extensions.list()
  if #ext_names == 0 then
    vim.health.info("Registered extensions: none")
  else
    vim.health.ok("Registered extensions: " .. table.concat(ext_names, ", "))
    extensions.run_health()
  end
end

return M

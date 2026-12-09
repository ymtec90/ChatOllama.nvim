local new_set = MiniTest.new_set
local expect = MiniTest.expect

local Config = require("chatollama.config")
local health = require("chatollama.health")
local system_mock = require("tests.helpers.system_mock")

local orig_health
local orig_os_uname
local orig_executable
local orig_env = {}

local ENV_KEYS = {
  "OLLAMA_KV_CACHE_TYPE",
  "OLLAMA_FLASH_ATTENTION",
  "OLLAMA_MAX_LOADED_MODELS",
  "OLLAMA_NUM_PARALLEL",
}

local T = new_set({
  hooks = {
    pre_case = function()
      orig_health = vim.health
      orig_os_uname = vim.uv.os_uname
      orig_executable = vim.fn.executable
      for _, k in ipairs(ENV_KEYS) do
        orig_env[k] = vim.env[k]
      end
    end,
    post_case = function()
      vim.health = orig_health
      ---@diagnostic disable-next-line: duplicate-set-field
      vim.uv.os_uname = orig_os_uname
      ---@diagnostic disable-next-line: duplicate-set-field
      vim.fn.executable = orig_executable
      for _, k in ipairs(ENV_KEYS) do
        vim.env[k] = orig_env[k]
      end
      Config.options = {}
      Config.active_preset = "edge_8gb"
      system_mock.restore()
    end,
  },
})

local function capture_health()
  local events = { start = {}, ok = {}, warn = {}, error = {}, info = {} }
  vim.health = {
    start = function(msg)
      table.insert(events.start, msg)
    end,
    ok = function(msg)
      table.insert(events.ok, msg)
    end,
    warn = function(msg)
      table.insert(events.warn, msg)
    end,
    error = function(msg)
      table.insert(events.error, msg)
    end,
    info = function(msg)
      table.insert(events.info, msg)
    end,
  }
  return events
end

T["parses Darwin vm_stat and swapusage"] = function()
  local vm_stat = [[
Mach Virtual Memory Statistics: (page size of 4096 bytes)
Pages free:                               100000.
Pages active:                             600000.
Pages inactive:                           200000.
Pages speculative:                         20000.
]]
  -- (100000 + 200000 + 20000) * 4096 / (1024 * 1024) = 1250 MB
  expect.equality(health.parse_darwin_vm_stat(vm_stat), 1250)
  expect.equality(health.parse_darwin_swap_mb("total = 2048.00M  used = 512.25M  free = 1535.75M"), 512)
  expect.equality(health.parse_darwin_swap_mb("total = 2.00G  used = 1.50G  free = 0.50G"), 1536)
end

T["passes cleanly on compliant edge_8gb i5-7300U macOS Sequoia host"] = function()
  Config.setup({ preset = "edge_8gb" })
  local events = capture_health()

  vim.env.OLLAMA_KV_CACHE_TYPE = "q8_0"
  vim.env.OLLAMA_FLASH_ATTENTION = "1"
  vim.env.OLLAMA_MAX_LOADED_MODELS = "1"
  vim.env.OLLAMA_NUM_PARALLEL = "1"

  ---@diagnostic disable-next-line: duplicate-set-field
  vim.uv.os_uname = function()
    return { sysname = "Darwin" }
  end
  ---@diagnostic disable-next-line: duplicate-set-field
  vim.fn.executable = function()
    return 1
  end

  system_mock.install(function(cmd)
    if cmd[1] == "sysctl" and cmd[3] == "hw.physicalcpu" then
      return { code = 0, stdout = "2\n" }
    elseif cmd[1] == "sysctl" and cmd[3] == "hw.logicalcpu" then
      return { code = 0, stdout = "4\n" }
    elseif cmd[1] == "sysctl" and cmd[3] == "hw.memsize" then
      return { code = 0, stdout = "8589934592\n" }
    elseif cmd[1] == "vm_stat" then
      return { code = 0, stdout = "Mach Virtual Memory Statistics: (page size of 4096 bytes)\nPages free: 256000.\n" }
    elseif cmd[1] == "sysctl" and cmd[3] == "vm.swapusage" then
      return { code = 0, stdout = "total = 1024.00M  used = 128.00M  free = 896.00M" }
    elseif cmd[1] == "curl" and cmd[#cmd]:match("/api/tags$") then
      return { code = 0, stdout = '{"models":[{"name":"lfm3:1.7b-q4_K_M","size":1153433600}]}' }
    elseif cmd[1] == "curl" and cmd[#cmd]:match("/api/ps$") then
      return { code = 0, stdout = '{"models":[{"name":"lfm3:1.7b-q4_K_M","size":1258291200}]}' }
    end
    return { code = 0, stdout = "" }
  end)

  health.check()

  expect.equality(events.error, {})
  expect.equality(events.warn, {})
  expect.equality(table.concat(events.info, "\n"):match("Liquid AI Fallback Level: C") ~= nil, true)
end

T["warns on oversized model, missing env vars, and num_thread > physical_cores"] = function()
  Config.setup({
    preset = "edge_8gb",
    inference = { num_thread = 4 },
    models = { chat = { model = "qwen2.5-coder:7b" } },
  })
  local events = capture_health()

  vim.env.OLLAMA_KV_CACHE_TYPE = nil
  vim.env.OLLAMA_FLASH_ATTENTION = nil
  vim.env.OLLAMA_MAX_LOADED_MODELS = nil
  vim.env.OLLAMA_NUM_PARALLEL = nil

  ---@diagnostic disable-next-line: duplicate-set-field
  vim.uv.os_uname = function()
    return { sysname = "Darwin" }
  end
  ---@diagnostic disable-next-line: duplicate-set-field
  vim.fn.executable = function()
    return 1
  end

  system_mock.install(function(cmd)
    if cmd[1] == "sysctl" and cmd[3] == "hw.physicalcpu" then
      return { code = 0, stdout = "2\n" }
    elseif cmd[1] == "sysctl" and cmd[3] == "hw.logicalcpu" then
      return { code = 0, stdout = "4\n" }
    elseif cmd[1] == "sysctl" and cmd[3] == "hw.memsize" then
      return { code = 0, stdout = "8589934592\n" }
    elseif cmd[1] == "vm_stat" then
      return { code = 0, stdout = "Mach Virtual Memory Statistics: (page size of 4096 bytes)\nPages free: 64000.\n" }
    elseif cmd[1] == "sysctl" and cmd[3] == "vm.swapusage" then
      return { code = 0, stdout = "total = 2048.00M  used = 1500.00M  free = 548.00M" }
    elseif cmd[1] == "curl" and cmd[#cmd]:match("/api/tags$") then
      return { code = 0, stdout = '{"models":[{"name":"qwen2.5-coder:7b","size":4928307200}]}' }
    elseif cmd[1] == "curl" and cmd[#cmd]:match("/api/ps$") then
      return { code = 0, stdout = '{"models":[]}' }
    end
    return { code = 0, stdout = "" }
  end)

  health.check()

  local warns = table.concat(events.warn, "\n")
  expect.equality(warns:match("exceeds physical cores") ~= nil, true)
  expect.equality(warns:match("OLLAMA_KV_CACHE_TYPE=q8_0") ~= nil, true)
  expect.equality(warns:match("exceeds preset ram_budget_mb %(2200 MB%)") ~= nil, true)
  expect.equality(warns:match("High swap usage detected") ~= nil, true)
end

T["reports error when Ollama daemon is unreachable"] = function()
  Config.setup({ preset = "edge_8gb" })
  local events = capture_health()

  ---@diagnostic disable-next-line: duplicate-set-field
  vim.uv.os_uname = function()
    return { sysname = "Linux" }
  end
  ---@diagnostic disable-next-line: duplicate-set-field
  vim.fn.executable = function()
    return 1
  end

  system_mock.install(function(cmd)
    if cmd[1] == "curl" then
      return { code = 7, stderr = "Failed to connect to 127.0.0.1 port 11434" }
    end
    return { code = 0, stdout = "" }
  end)

  health.check()
  expect.equality(#events.error, 1)
  expect.equality(events.error[1]:match("Ollama unreachable") ~= nil, true)
end

T["reports Liquid AI Level A when decision and embed are healthy"] = function()
  vim.env.OLLAMA_KV_CACHE_TYPE = "q8_0"
  vim.env.OLLAMA_FLASH_ATTENTION = "1"
  vim.env.OLLAMA_MAX_LOADED_MODELS = "1"
  vim.env.OLLAMA_NUM_PARALLEL = "1"
  Config.setup({
    preset = "edge_8gb",
    providers = { decision = { enabled = true } },
    models = {
      embed = { enabled = true, model = "lfm2.5-embedding:350m" },
      router = { enabled = true, model = "d1-omni:600m" },
    },
  })
  local events = capture_health()

  ---@diagnostic disable-next-line: duplicate-set-field
  vim.uv.os_uname = function()
    return { sysname = "Linux" }
  end
  ---@diagnostic disable-next-line: duplicate-set-field
  vim.fn.executable = function()
    return 1
  end

  system_mock.install(function(cmd)
    local url = cmd[#cmd]
    if url:match("/api/tags$") then
      return {
        code = 0,
        stdout = '{"models":[{"name":"lfm3:1.7b-q4_K_M","size":1153433600},{"name":"lfm2.5-embedding:350m","size":367001600}]}',
      }
    elseif url:match("/api/ps$") then
      return { code = 0, stdout = '{"models":[]}' }
    elseif url:match("/health$") then
      return { code = 0, stdout = '{"status":"ok"}' }
    end
    return { code = 0, stdout = "" }
  end)

  health.check()
  local infos = table.concat(events.info, "\n")
  local oks = table.concat(events.ok, "\n")
  expect.equality(events.warn, {})
  expect.equality(infos:match("Liquid AI Fallback Level: A") ~= nil, true)
  expect.equality(oks:match("Decision provider %(d1/encoder%) reachable") ~= nil, true)
end

T["health reports disabled router cleanly when decision is enabled but router model is disabled"] = function()
  Config.setup({
    preset = "edge_8gb",
    providers = { decision = { enabled = true } },
    models = {
      router = { enabled = false, model = "d1-omni:600m" },
    },
  })
  local events = capture_health()

  ---@diagnostic disable-next-line: duplicate-set-field
  vim.uv.os_uname = function()
    return { sysname = "Linux" }
  end
  ---@diagnostic disable-next-line: duplicate-set-field
  vim.fn.executable = function()
    return 1
  end

  system_mock.install(function(cmd)
    local url = cmd[#cmd]
    if url:match("/api/tags$") then
      return { code = 0, stdout = '{"models":[{"name":"lfm3:1.7b-q4_K_M","size":1153433600}]}' }
    elseif url:match("/api/ps$") then
      return { code = 0, stdout = '{"models":[]}' }
    elseif url:match("/health$") then
      return { code = 0, stdout = '{"status":"ok"}' }
    end
    return { code = 0, stdout = "" }
  end)

  health.check()
  local infos = table.concat(events.info, "\n")
  local oks = table.concat(events.ok, "\n")
  expect.equality(infos:match("Role 'router' disabled %(d1%-omni:600m%)") ~= nil, true)
  expect.equality(oks:match("Role 'router': d1%-omni:600m via decision provider"), nil)
end

return T

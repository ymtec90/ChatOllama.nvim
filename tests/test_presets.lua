local new_set = MiniTest.new_set
local expect = MiniTest.expect

local presets = require("chatollama.presets")
local system_mock = require("tests.helpers.system_mock")

local orig_os_uname

local T = new_set({
  hooks = {
    pre_case = function()
      orig_os_uname = vim.uv.os_uname
    end,
    post_case = function()
      system_mock.restore()
      ---@diagnostic disable-next-line: duplicate-set-field
      vim.uv.os_uname = orig_os_uname
    end,
  },
})

T["resolve_name"] = new_set()

T["resolve_name"]["defaults to edge_8gb when omitted"] = function()
  local name, err = presets.resolve_name(nil)
  expect.equality(name, "edge_8gb")
  expect.equality(err, nil)
end

T["resolve_name"]["maps hackintosh_i5_7300u_8gb alias to edge_8gb"] = function()
  local name, err = presets.resolve_name("hackintosh_i5_7300u_8gb")
  expect.equality(name, "edge_8gb")
  expect.equality(err, nil)
end

T["resolve_name"]["returns error on unknown preset"] = function()
  local name, err = presets.resolve_name("ultra_64gb")
  expect.equality(name, nil)
  expect.no_equality(err, nil)
  assert(err, "expected error for unknown preset")
  expect.equality(err:match("Unknown preset") ~= nil, true)
end

T["edge_8gb"] = new_set()

T["edge_8gb"]["matches i5-7300U 8GB Sequoia invariants"] = function()
  local p = presets.get("edge_8gb")
  expect.equality(p.preset, "edge_8gb")
  expect.equality(p.inference.num_thread, 2)
  expect.equality(p.inference.num_batch, 64)
  expect.equality(p.inference.num_ctx, 4096)
  expect.equality(p.inference.low_power_num_ctx, 2048)
  expect.equality(p.inference.max_output_tokens, 768)
  expect.equality(p.inference.keep_alive, "45s")
  expect.equality(p.inference.memory_policy, "single_active")
  expect.equality(p.inference.ram_budget_mb, 2200)
  expect.equality(p.agent.max_steps, 5)
  expect.equality(p.agent.rag.auto_index, false)
  expect.equality(p.models.chat.model, "lfm3:1.7b-q4_K_M")
  expect.equality(p.models.embed.enabled, false)
  expect.equality(p.models.router.enabled, false)
end

T["edge_8gb"]["resolves identically via hackintosh_i5_7300u_8gb alias"] = function()
  local a = presets.get("edge_8gb")
  local b = presets.get("hackintosh_i5_7300u_8gb")
  expect.equality(a, b)
end

T["edge_8gb"]["applies low_power mode with num_ctx = 2048"] = function()
  local p = presets.get("edge_8gb", { low_power = true })
  expect.equality(p.inference.num_ctx, 2048)
end

T["balanced_16gb"] = new_set()

T["balanced_16gb"]["uses coexist_embed and physical_cores - 1 threads"] = function()
  local p = presets.get("balanced_16gb", { physical_cores = 6 })
  expect.equality(p.preset, "balanced_16gb")
  expect.equality(p.inference.num_thread, 5)
  expect.equality(p.inference.num_batch, 256)
  expect.equality(p.inference.num_ctx, 8192)
  expect.equality(p.inference.memory_policy, "coexist_embed")
  expect.equality(p.inference.ram_budget_mb, 8192)
  expect.equality(p.models.embed.enabled, true)
end

T["custom"] = function()
  local p = presets.get("custom")
  expect.equality(p, { preset = "custom" })
end

T["detect_physical_cores"] = function()
  ---@diagnostic disable-next-line: duplicate-set-field
  vim.uv.os_uname = function()
    return { sysname = "Darwin" }
  end
  system_mock.install(function(cmd)
    if cmd[1] == "sysctl" then
      return { code = 0, stdout = "2\n" }
    end
    return { code = 1 }
  end)

  expect.equality(presets.detect_physical_cores(), 2)
end

T["list"] = function()
  local items = presets.list()
  expect.equality(#items, 3)
  expect.equality(items[3].name, "edge_8gb")
  expect.equality(items[3].aliases, { "hackintosh_i5_7300u_8gb" })
end

return T

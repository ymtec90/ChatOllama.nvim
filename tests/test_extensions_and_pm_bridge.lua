local new_set = MiniTest.new_set
local expect = MiniTest.expect

local Config = require("chatollama.config")
local extensions = require("chatollama.extensions")
local prompts = require("chatollama.prompts")
local context = require("chatollama.context")
local commands = require("chatollama.commands")
local basket = require("chatollama.context.basket")
local pm_bridge = require("chatollama.integrations.pm_agent")

local tmp_dirs = {}
local orig_notify

local function make_dir()
  local d = vim.fn.tempname()
  vim.fn.mkdir(d, "p")
  table.insert(tmp_dirs, d)
  return d
end

local T = new_set({
  hooks = {
    pre_case = function()
      orig_notify = vim.notify
      ---@diagnostic disable-next-line: duplicate-set-field
      vim.notify = function() end
      Config.setup({ preset = "edge_8gb" })
      extensions.reset()
      prompts.reload()
      basket.clear({ all = true })
      package.loaded["pm_agent.basket"] = nil
    end,
    post_case = function()
      vim.notify = orig_notify
      extensions.reset()
      prompts.reload()
      basket.clear({ all = true })
      package.loaded["pm_agent.basket"] = nil
      for _, d in ipairs(tmp_dirs) do
        vim.fn.delete(d, "rf")
      end
      tmp_dirs = {}
    end,
  },
})

T["register_extension blocks core subcommand override and supports custom layers and sources"] = function()
  local bad_ok, bad_err = extensions.register({
    name = "bad_ext",
    subcommands = {
      chat = { run = function() end },
    },
  })
  expect.equality(bad_ok, false)
  expect.equality(tostring(bad_err):match("cannot override core subcommand") ~= nil, true)

  local ext_prompts = make_dir()
  local fd = assert(io.open(ext_prompts .. "/ext_helper.md", "w"))
  fd:write([[---
id: ext_helper
title: Extension Helper
category: coding
mode: chat
strategy: display
---
Extension body: {{input}}
]])
  fd:close()

  local ran_args = nil
  local health_called = false
  local ok, err = require("chatollama").register_extension({
    name = "demo_ext",
    prompts_dir = ext_prompts,
    personas = {
      demo_lead = {
        title = "Demo Lead",
        system_prompt = "Lead persona prompt",
        mode = "chat",
      },
    },
    context_sources = {
      ["@demo"] = function(arg)
        return { { label = "@demo:" .. arg, content = "custom context " .. arg } }
      end,
    },
    subcommands = {
      demo = {
        run = function(args)
          ran_args = args
        end,
        complete = function(lead)
          return vim.tbl_filter(function(x)
            return vim.startswith(x, lead)
          end, { "alpha", "beta" })
        end,
      },
    },
    on_health = function()
      health_called = true
    end,
  })

  expect.equality(ok, true)
  expect.equality(err, nil)

  local tpl = prompts.get("ext_helper")
  expect.no_equality(tpl, nil)
  expect.equality(tpl.source_layer, "extension")

  local blocks = context.build_context_blocks("Check @demo:42")
  expect.equality(#blocks, 1)
  expect.equality(blocks[1].label, "@demo:42")
  expect.equality(blocks[1].content, "custom context 42")

  local root_comp = commands.complete("de", ":ChatOllama de")
  expect.equality(vim.tbl_contains(root_comp, "demo"), true)
  local sub_comp = commands.complete("al", ":ChatOllama demo al")
  expect.equality(sub_comp, { "alpha" })

  commands.dispatch({ fargs = { "demo", "arg1" } })
  expect.equality(ran_args, { "arg1" })

  extensions.run_health()
  expect.equality(health_called, true)
end

T["pm_agent bridge detects optional pm_agent.basket and safely imports workspace files"] = function()
  expect.equality(pm_bridge.is_installed(), false)

  local ws = make_dir()
  local valid_file = ws .. "/inside.lua"
  local fd = assert(io.open(valid_file, "w"))
  fd:write("return 1\n")
  fd:close()

  package.loaded["pm_agent.basket"] = {
    get_all = function()
      return { valid_file, "/etc/passwd" }
    end,
  }

  expect.equality(pm_bridge.is_installed(), true)
  local ok, count = pm_bridge.import_basket({ workspace_root = ws })
  expect.equality(ok, true)
  expect.equality(count, 1)
  expect.equality(basket.count({ workspace_root = ws }), 1)
end

return T

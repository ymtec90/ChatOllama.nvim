local Config = require("chatollama.config")

local M = {}

local function setup_highlights()
  vim.api.nvim_set_hl(0, "ChatOllamaDiffAdd", { fg = "#a6e3a1", bg = "#1e3a2f", default = true })
  vim.api.nvim_set_hl(0, "ChatOllamaDiffDel", { fg = "#f38ba8", bg = "#3a1e2f", default = true })
  vim.api.nvim_set_hl(0, "ChatOllamaWinbar", { fg = "#cdd6f4", bg = "#1e1e2e", default = true })
  vim.api.nvim_set_hl(0, "ChatOllamaRoleUser", { fg = "#89b4fa", bold = true, default = true })
  vim.api.nvim_set_hl(0, "ChatOllamaRoleAssistant", { fg = "#a6e3a1", bold = true, default = true })
  vim.api.nvim_set_hl(0, "ChatOllamaToolBlock", { fg = "#a6adc8", italic = true, default = true })
end

---@param options? table
---@return table
function M.setup(options)
  setup_highlights()
  local opts = Config.setup(options)
  local prompts = require("chatollama.prompts")
  prompts.setup_hot_reload()
  return opts
end

---@param opts? table
function M.open_chat(opts)
  require("chatollama.commands").dispatch(vim.tbl_extend("force", opts or {}, { fargs = { "chat" } }))
end

---@param prompt? string
function M.open_agent(prompt)
  local fargs = prompt and { "agent", prompt } or { "agent" }
  require("chatollama.commands").dispatch({ fargs = fargs })
end

---@param instruction? string
---@param opts? table
function M.edit(instruction, opts)
  local fargs = instruction and { "edit", instruction } or { "edit" }
  require("chatollama.commands").dispatch(vim.tbl_extend("force", opts or {}, { fargs = fargs }))
end

---@param template_id? string
---@param args? string[]
---@param opts? table
function M.run(template_id, args, opts)
  local fargs = { "run" }
  if template_id then
    table.insert(fargs, template_id)
  end
  for _, a in ipairs(args or {}) do
    table.insert(fargs, a)
  end
  require("chatollama.commands").dispatch(vim.tbl_extend("force", opts or {}, { fargs = fargs }))
end

---@param subcmd? string
---@param args? string[]
function M.prompt(subcmd, args)
  local fargs = { "prompt", subcmd or "list" }
  for _, a in ipairs(args or {}) do
    table.insert(fargs, a)
  end
  require("chatollama.commands").dispatch({ fargs = fargs })
end

---@param name? string
function M.preset(name)
  local fargs = name and { "preset", name } or { "preset" }
  require("chatollama.commands").dispatch({ fargs = fargs })
end

function M.models()
  require("chatollama.commands").dispatch({ fargs = { "models" } })
end

function M.status()
  require("chatollama.commands").dispatch({ fargs = { "status" } })
end

function M.stop()
  require("chatollama.commands").dispatch({ fargs = { "stop" } })
end

return M

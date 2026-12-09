local policy = require("chatollama.agent.policy")
local diagnostics_lsp = require("chatollama.agent.tools.diagnostics_lsp")
local edit_buffer_diff = require("chatollama.agent.tools.edit_buffer_diff")
local list_files = require("chatollama.agent.tools.list_files")
local read_file = require("chatollama.agent.tools.read_file")
local run_shell = require("chatollama.agent.tools.run_shell")
local search_grep = require("chatollama.agent.tools.search_grep")

local M = {}

local REGISTRY = {
  read_file = read_file,
  search_grep = search_grep,
  list_files = list_files,
  diagnostics_lsp = diagnostics_lsp,
  edit_buffer_diff = edit_buffer_diff,
  run_shell = run_shell,
}

local ORDERED_NAMES = {
  "read_file",
  "search_grep",
  "list_files",
  "diagnostics_lsp",
  "edit_buffer_diff",
  "run_shell",
}

---@return string[]
function M.list()
  return vim.deepcopy(ORDERED_NAMES)
end

---@param name string
---@return table?
function M.get(name)
  return REGISTRY[name]
end

---@param allowed_names? string[]
---@return table[]
function M.schemas(allowed_names)
  local allow_map = nil
  if type(allowed_names) == "table" and #allowed_names > 0 then
    allow_map = {}
    for _, n in ipairs(allowed_names) do
      allow_map[n] = true
    end
  end

  local out = {}
  for _, name in ipairs(ORDERED_NAMES) do
    if not allow_map or allow_map[name] then
      table.insert(out, vim.deepcopy(REGISTRY[name].schema))
    end
  end
  return out
end

---@param name string
---@param args? table
---@param ctx? table
---@param cb fun(res: table)
function M.execute(name, args, ctx, cb)
  local tool = REGISTRY[name]
  if not tool then
    cb({
      ok = false,
      blocked = true,
      error = string.format("Unknown tool '%s' (closed MVP toolset)", tostring(name)),
    })
    return
  end

  local eval = policy.evaluate(name, args, ctx)
  if not eval.allowed then
    cb({
      ok = false,
      blocked = true,
      error = eval.reason or string.format("Policy blocked tool '%s'", name),
    })
    return
  end

  tool.run(args or {}, ctx or {}, cb)
end

return M

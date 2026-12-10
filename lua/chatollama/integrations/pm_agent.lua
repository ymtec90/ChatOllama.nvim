local Config = require("chatollama.config")
local policy = require("chatollama.agent.policy")

local M = {}

---@return boolean
function M.is_installed()
  local ok = pcall(require, "pm_agent.basket")
  return ok == true
end

function M.register_legacy_commands()
  local mapping = {
    { name = "PMAgent", fargs = { "pm", "chat" }, desc = "ChatOllama PM: Tech Lead Chat (pm-agent alias)" },
    { name = "PMReview", fargs = { "pm", "review" }, desc = "ChatOllama PM: Review Current Buffer (pm-agent alias)" },
    { name = "PMAdd", fargs = { "basket", "add" }, desc = "ChatOllama Basket: Add Current Buffer (pm-agent alias)" },
    { name = "PMBasket", fargs = { "pm", "basket" }, desc = "ChatOllama PM: Manage & Review Basket (pm-agent alias)" },
    { name = "PMProject", fargs = { "pm", "project" }, desc = "ChatOllama PM: Project RAG Review (pm-agent alias)" },
    { name = "PMAction", fargs = { "pm", "action" }, desc = "ChatOllama PM: Specialized Actions (pm-agent alias)" },
  }

  for _, item in ipairs(mapping) do
    vim.api.nvim_create_user_command(item.name, function(cmd_opts)
      local fargs = vim.deepcopy(item.fargs)
      if type(cmd_opts.fargs) == "table" and #cmd_opts.fargs > 0 then
        for _, arg in ipairs(cmd_opts.fargs) do
          table.insert(fargs, arg)
        end
      end
      require("chatollama.commands").dispatch({
        fargs = fargs,
        range = cmd_opts.range,
        line1 = cmd_opts.line1,
        line2 = cmd_opts.line2,
      })
    end, { nargs = "*", desc = item.desc })
  end
end

---@param opts? { workspace_root?: string }
---@return boolean, integer|string
function M.import_basket(opts)
  local ok, pm_basket = pcall(require, "pm_agent.basket")
  if not ok or type(pm_basket) ~= "table" or type(pm_basket.get_all) ~= "function" then
    return false, "pm-agent.nvim (pm_agent.basket) is not loaded or installed"
  end

  local raw_files = pm_basket.get_all()
  if type(raw_files) ~= "table" or #raw_files == 0 then
    return true, 0
  end

  local basket = require("chatollama.context.basket")
  local root = policy.get_workspace_root(opts)
  local cfg = Config.options or {}
  local max_files = (cfg.basket and tonumber(cfg.basket.max_files)) or 8
  local added = 0

  for _, fpath in ipairs(raw_files) do
    if basket.count({ workspace_root = root }) >= max_files then
      break
    end
    local candidate = (type(fpath) == "string" and vim.uv.fs_realpath(fpath)) or fpath
    local safe_path = select(1, policy.resolve_safe_path(candidate, root))
    if safe_path then
      local add_ok = basket.add(safe_path, { workspace_root = root })
      if add_ok then
        added = added + 1
      end
    end
  end

  return true, added
end

---@param workspace_root? string
---@return string?
function M.detect_legacy_history(workspace_root)
  local root = policy.get_workspace_root({ workspace_root = workspace_root })
  local path = root .. "/.pm-agent-history.json"
  if vim.fn.filereadable(path) == 1 then
    return path
  end
  return nil
end

return M

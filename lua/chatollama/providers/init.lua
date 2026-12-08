local Config = require("chatollama.config")
local ollama = require("chatollama.providers.ollama")
local openai_compat = require("chatollama.providers.openai_compat")

local M = {}

local PROVIDERS = {
  ollama = ollama,
  openai_compat = openai_compat,
  llamacpp = openai_compat,
}

M.state = {
  active_model = nil,
  active_role = nil,
  resident_by_group = {},
}

---@type table?
M.last_metrics = nil

function M.reset_state()
  M.state = {
    active_model = nil,
    active_role = nil,
    resident_by_group = {},
  }
  M.last_metrics = nil
end

---@param name? string
---@return table?, string?
function M.get(name)
  local provider_name = name or (Config.options.providers and Config.options.providers.default) or "ollama"
  local mod = PROVIDERS[provider_name]
  if not mod then
    return nil, string.format("Unknown provider '%s'", tostring(provider_name))
  end
  return mod, nil
end

---@param role string
---@return "embed"|"router"|"gen"
local function role_group(role)
  if role == "embed" then
    return "embed"
  end
  if role == "router" then
    return "router"
  end
  return "gen"
end

---@param model_name string
---@param res any
---@return string?
local function report_unload_failure(model_name, res)
  if type(res) == "table" and res.ok == false then
    local err_msg = string.format("failed to unload '%s': %s", model_name, tostring(res.error or "unknown error"))
    vim.notify("ChatOllama: " .. err_msg, vim.log.levels.WARN)
    return err_msg
  end
  return nil
end

---@param role string
---@param model string
---@param cfg? table
---@param cb fun(err?: string)
---@param opts? { check_ps?: boolean, provider?: table }
function M.ensure_model_policy(role, model, cfg, cb, opts)
  cfg = cfg or Config.options
  opts = opts or {}
  local provider = opts.provider or M.get()
  local policy = (cfg.inference and cfg.inference.memory_policy) or "single_active"

  local function finish(unload_err)
    M.state.active_model = model
    M.state.active_role = role
    M.state.resident_by_group[role_group(role)] = model
    cb(unload_err)
  end

  if not provider then
    finish()
    return
  end

  if policy == "single_active" then
    local to_unload = {}
    if M.state.active_model and M.state.active_model ~= model then
      table.insert(to_unload, M.state.active_model)
    end

    local function unload_list(list)
      if #list == 0 then
        finish()
        return
      end
      local pending = #list
      local unload_errors = {}
      for _, prev_model in ipairs(list) do
        provider.unload(prev_model, function(res)
          local err_msg = report_unload_failure(prev_model, res)
          if err_msg then
            table.insert(unload_errors, err_msg)
          end
          pending = pending - 1
          if pending == 0 then
            finish(#unload_errors > 0 and table.concat(unload_errors, "; ") or nil)
          end
        end)
      end
    end

    if opts.check_ps and provider.ps then
      provider.ps(function(ps_res)
        if ps_res.ok and type(ps_res.models) == "table" then
          local seen = {}
          for _, m in ipairs(to_unload) do
            seen[m] = true
          end
          for _, m in ipairs(ps_res.models) do
            if m.name and m.name ~= model and not seen[m.name] then
              seen[m.name] = true
              table.insert(to_unload, m.name)
            end
          end
        end
        unload_list(to_unload)
      end)
      return
    end

    unload_list(to_unload)
    return
  end

  if policy == "coexist_embed" then
    local grp = role_group(role)
    local prev_in_group = M.state.resident_by_group[grp]
    if prev_in_group and prev_in_group ~= model then
      provider.unload(prev_in_group, function(res)
        finish(report_unload_failure(prev_in_group, res))
      end)
      return
    end
  end

  finish()
end

---@param model_size_mb? number
---@param cfg? table
---@return { ok: boolean, budget_mb?: number, model_mb?: number, warning?: string }
function M.check_ram_budget(model_size_mb, cfg)
  cfg = cfg or Config.options
  local budget_mb = cfg.inference and cfg.inference.ram_budget_mb
  if not budget_mb or not model_size_mb then
    return { ok = true, budget_mb = budget_mb, model_mb = model_size_mb }
  end
  if model_size_mb > budget_mb then
    return {
      ok = false,
      budget_mb = budget_mb,
      model_mb = model_size_mb,
      warning = string.format(
        "Model size (%.1f MB) exceeds preset ram_budget_mb (%d MB); swap risk on 8 GB hosts",
        model_size_mb,
        budget_mb
      ),
    }
  end
  return { ok = true, budget_mb = budget_mb, model_mb = model_size_mb }
end

---@param installed_models? table[]
---@param target_name? string
---@return boolean
local function model_is_available(installed_models, target_name)
  if not target_name or target_name == "" then
    return false
  end
  if installed_models == nil then
    return true
  end
  for _, item in ipairs(installed_models) do
    local name = type(item) == "table" and item.name or item
    if type(name) == "string" and (name == target_name or name:match("^" .. vim.pesc(target_name) .. ":")) then
      return true
    end
  end
  return false
end

---@param cfg? table
---@param installed_models? table[]
---@return "A"|"B"|"C"
function M.detect_fallback_level(cfg, installed_models)
  cfg = cfg or Config.options
  local models = cfg.models or {}
  local decision_cfg = (cfg.providers and cfg.providers.decision) or {}

  local embed_enabled = models.embed and models.embed.enabled == true
  local embed_ok = embed_enabled and model_is_available(installed_models, models.embed.model)

  local router_enabled = models.router and models.router.enabled == true and decision_cfg.enabled == true
  local router_ok = router_enabled and model_is_available(installed_models, models.router.model)

  if embed_ok and router_ok then
    return "A"
  end
  if embed_ok then
    return "B"
  end
  return "C"
end

---@param role? "chat"|"edit"|"agent"|"embed"|"router"
---@param req table
---@param callbacks table
---@return { cancel: fun(), is_active: fun(): boolean }
function M.chat_stream(role, req, callbacks)
  callbacks = callbacks or {}
  local r = role or "chat"
  local role_cfg = Config.get_model_config(r)
  local cfg = Config.options
  local provider, err = M.get(req.provider)
  if not provider then
    if callbacks.on_error then
      callbacks.on_error(err or "Provider unavailable")
    end
    return {
      cancel = function() end,
      is_active = function()
        return false
      end,
    }
  end

  local merged_req = vim.tbl_extend("keep", vim.deepcopy(req or {}), role_cfg)
  local policy = (cfg.inference and cfg.inference.memory_policy) or "single_active"
  local should_check_ps = req.check_ps
  if should_check_ps == nil and policy == "single_active" and M.state.active_model ~= merged_req.model then
    should_check_ps = true
  end

  local cancelled = false
  local inner_handle = nil

  M.ensure_model_policy(r, merged_req.model, cfg, function()
    if cancelled then
      return
    end
    inner_handle = provider.chat_stream(merged_req, {
      on_chunk = callbacks.on_chunk,
      on_error = callbacks.on_error,
      on_done = function(res)
        M.last_metrics = res.metrics
        if callbacks.on_done then
          callbacks.on_done(res)
        end
      end,
    })
  end, { check_ps = should_check_ps, provider = provider })

  return {
    cancel = function()
      cancelled = true
      if inner_handle then
        inner_handle.cancel()
      end
    end,
    is_active = function()
      if cancelled then
        return false
      end
      if inner_handle then
        return inner_handle.is_active()
      end
      return true
    end,
  }
end

return M

local Config = require("chatollama.config")
local decision = require("chatollama.providers.decision")
local ollama = require("chatollama.providers.ollama")
local openai_compat = require("chatollama.providers.openai_compat")

local M = {}

local PROVIDERS = {
  ollama = ollama,
  openai_compat = openai_compat,
  llamacpp = openai_compat,
  decision = decision,
}

M.state = {
  active_model = nil,
  active_role = nil,
  active_provider = nil,
  resident_by_group = {},
  resident_provider_by_group = {},
  last_resident_ram_mb = nil,
}

---@type table?
M.last_metrics = nil

function M.reset_state()
  M.state = {
    active_model = nil,
    active_role = nil,
    active_provider = nil,
    resident_by_group = {},
    resident_provider_by_group = {},
    last_resident_ram_mb = nil,
  }
  M.last_metrics = nil
end

---@param name? string
---@return table?, string?, string?
function M.get(name)
  local provider_name = name or (Config.options.providers and Config.options.providers.default) or "ollama"
  local mod = PROVIDERS[provider_name]
  if not mod then
    return nil, string.format("Unknown provider '%s'", tostring(provider_name)), provider_name
  end
  return mod, nil, provider_name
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
---@param opts? { check_ps?: boolean, provider?: table, provider_name?: string, on_transition?: fun(msg: string) }
function M.ensure_model_policy(role, model, cfg, cb, opts)
  cfg = cfg or Config.options
  opts = opts or {}
  local default_provider, _, default_name = M.get()
  local provider = opts.provider or default_provider
  local provider_name = opts.provider_name
  if not opts.provider and not provider_name then
    provider_name = default_name
  end
  local policy = (cfg.inference and cfg.inference.memory_policy) or "single_active"

  local function finish(unload_err)
    local grp = role_group(role)
    M.state.active_model = model
    M.state.active_role = role
    M.state.active_provider = provider_name
    M.state.resident_by_group[grp] = model
    M.state.resident_provider_by_group[grp] = provider_name
    cb(unload_err)
  end

  if not provider then
    finish()
    return
  end

  if policy == "single_active" then
    local to_unload = {}
    local unload_providers = {}
    if M.state.active_model and M.state.active_model ~= model then
      table.insert(to_unload, M.state.active_model)
      local prev_prov = (M.state.active_provider and M.get(M.state.active_provider)) or provider
      unload_providers[M.state.active_model] = prev_prov
    end

    local function unload_list(list)
      if #list == 0 then
        finish()
        return
      end
      if opts.on_transition then
        opts.on_transition(string.format("unloading %s -> loading %s", table.concat(list, ", "), model))
      end
      local pending = #list
      local unload_errors = {}
      for _, prev_model in ipairs(list) do
        local u_prov = unload_providers[prev_model] or provider
        u_prov.unload(prev_model, function(res)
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
            if m.name == model and type(m.size_mb) == "number" then
              M.state.last_resident_ram_mb = m.size_mb
            elseif m.name and m.name ~= model and not seen[m.name] then
              seen[m.name] = true
              table.insert(to_unload, m.name)
              unload_providers[m.name] = provider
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
      if opts.on_transition then
        opts.on_transition(string.format("unloading %s -> loading %s", prev_in_group, model))
      end
      local prev_prov = (M.state.resident_provider_by_group[grp] and M.get(M.state.resident_provider_by_group[grp]))
        or provider
      prev_prov.unload(prev_in_group, function(res)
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
---@param opts? { decision_healthy?: boolean }
---@return "A"|"B"|"C"
function M.detect_fallback_level(cfg, installed_models, opts)
  cfg = cfg or Config.options
  opts = opts or {}
  local models = cfg.models or {}
  local decision_cfg = (cfg.providers and cfg.providers.decision) or {}

  local embed_enabled = models.embed and models.embed.enabled == true
  local embed_ok = embed_enabled and model_is_available(installed_models, models.embed.model)

  local router_enabled = models.router and models.router.enabled == true and decision_cfg.enabled == true
  local router_ok
  if opts.decision_healthy ~= nil then
    router_ok = router_enabled and opts.decision_healthy == true
  else
    router_ok = router_enabled and model_is_available(installed_models, models.router.model)
  end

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
  local provider, err, provider_name = M.get(req.provider)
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
  end, {
    check_ps = should_check_ps,
    provider = provider,
    provider_name = provider_name,
    on_transition = callbacks.on_transition,
  })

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

---@param req table
---@param cb fun(res: table)
---@param opts? { on_transition?: fun(msg: string) }
---@return { cancel: fun() }
function M.embed(req, cb, opts)
  req = req or {}
  opts = opts or {}
  if vim.tbl_isempty(Config.options) then
    Config.setup()
  end

  local role_cfg = Config.get_model_config("embed")
  local cfg = Config.options
  local provider, err, provider_name = M.get(req.provider)
  if not provider or not provider.embed then
    cb({ ok = false, error = err or "Embed provider unavailable" })
    return { cancel = function() end }
  end

  local merged_req = vim.tbl_extend("keep", vim.deepcopy(req), role_cfg)
  local policy = (cfg.inference and cfg.inference.memory_policy) or "single_active"
  local should_check_ps = req.check_ps
  if should_check_ps == nil and policy == "single_active" and M.state.active_model ~= merged_req.model then
    should_check_ps = true
  end

  local cancelled = false
  local inner_handle = nil

  M.ensure_model_policy("embed", merged_req.model, cfg, function()
    if cancelled then
      return
    end
    inner_handle = provider.embed(merged_req, function(emb_res)
      if not emb_res or not emb_res.ok then
        if M.state.active_role == "embed" then
          M.state.active_model = nil
          M.state.active_role = nil
          M.state.active_provider = nil
        end
        M.state.resident_by_group.embed = nil
        M.state.resident_provider_by_group.embed = nil
      end
      cb(emb_res)
    end)
  end, {
    check_ps = should_check_ps,
    provider = provider,
    provider_name = provider_name,
    on_transition = opts.on_transition or req.on_transition,
  })

  return {
    cancel = function()
      cancelled = true
      if inner_handle and inner_handle.cancel then
        inner_handle.cancel()
      end
    end,
  }
end

---@param req table
---@param cb fun(res: table)
---@param opts? { on_transition?: fun(msg: string) }
---@return { cancel: fun() }
function M.decide(req, cb, opts)
  req = req or {}
  opts = opts or {}
  if vim.tbl_isempty(Config.options) then
    Config.setup()
  end

  local cfg = Config.options
  local decision_cfg = (cfg.providers and cfg.providers.decision) or {}
  local router_cfg = (cfg.models and cfg.models.router) or {}

  if decision_cfg.enabled ~= true or router_cfg.enabled ~= true then
    cb({ ok = false, fallback = true, error = "Decision router is disabled" })
    return { cancel = function() end }
  end

  local provider, err, provider_name = M.get(req.provider or decision_cfg.provider or "decision")
  if not provider or not provider.decide then
    cb({ ok = false, fallback = true, error = err or "Decision provider unavailable" })
    return { cancel = function() end }
  end

  local role_cfg = Config.get_model_config("router")
  local merged_req = vim.tbl_extend("keep", vim.deepcopy(req), role_cfg)
  local policy = (cfg.inference and cfg.inference.memory_policy) or "single_active"
  local should_check_ps = req.check_ps
  if should_check_ps == nil and policy == "single_active" and M.state.active_model ~= merged_req.model then
    should_check_ps = true
  end

  local unload_provider = M.get() or provider
  local cancelled = false
  local inner_handle = nil

  M.ensure_model_policy("router", merged_req.model, cfg, function()
    if cancelled then
      return
    end
    inner_handle = provider.decide(merged_req, function(dec_res)
      if not dec_res or not dec_res.ok then
        -- Do not leave unreachable router marked as resident
        if M.state.active_role == "router" then
          M.state.active_model = nil
          M.state.active_role = nil
          M.state.active_provider = nil
        end
        M.state.resident_by_group.router = nil
        M.state.resident_provider_by_group.router = nil
      end
      cb(dec_res)
    end)
  end, {
    check_ps = should_check_ps,
    provider = unload_provider,
    provider_name = provider_name,
    on_transition = opts.on_transition or req.on_transition,
  })

  return {
    cancel = function()
      cancelled = true
      if inner_handle and inner_handle.cancel then
        inner_handle.cancel()
      end
    end,
  }
end

---@param cb? fun()
function M.unload_all(cb)
  local targets = {}
  local seen = {}

  local function add_target(model_name, prov_name)
    if type(model_name) ~= "string" or model_name == "" then
      return
    end
    local key = tostring(prov_name or "") .. "::" .. model_name
    if not seen[key] then
      seen[key] = true
      table.insert(targets, { model = model_name, provider_name = prov_name })
    end
  end

  for grp, model_name in pairs(M.state.resident_by_group or {}) do
    local prov_name = M.state.resident_provider_by_group and M.state.resident_provider_by_group[grp]
    add_target(model_name, prov_name)
  end
  add_target(M.state.active_model, M.state.active_provider)

  if #targets == 0 then
    M.reset_state()
    if cb then
      cb()
    end
    return
  end

  local pending = #targets
  local function done_one()
    pending = pending - 1
    if pending == 0 then
      M.reset_state()
      if cb then
        cb()
      end
    end
  end

  for _, item in ipairs(targets) do
    local prov = (item.provider_name and M.get(item.provider_name)) or M.get()
    if prov and prov.unload then
      prov.unload(item.model, function()
        done_one()
      end)
    else
      done_one()
    end
  end
end

return M

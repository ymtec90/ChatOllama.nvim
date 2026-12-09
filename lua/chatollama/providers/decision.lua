local Config = require("chatollama.config")

local M = {}

---@param opts? table
---@return string, integer
local function get_transport_opts(opts)
  local dec_cfg = (Config.options.providers and Config.options.providers.decision) or {}
  local base_url = (opts and opts.base_url) or dec_cfg.base_url or "http://127.0.0.1:11435"
  base_url = base_url:gsub("/+$", "")
  local timeout_ms = (opts and opts.timeout_ms) or dec_cfg.timeout_ms or 10000
  return base_url, timeout_ms
end

---@param url string
---@param method "GET"|"POST"
---@param payload? table
---@param opts? table
---@return string[], string?, integer
local function build_curl_args(url, method, payload, opts)
  local _, timeout_ms = get_transport_opts(opts)
  local max_time = tostring(math.max(1, math.ceil(timeout_ms / 1000)))
  local args = {
    "curl",
    "--silent",
    "--show-error",
    "--max-time",
    max_time,
    "-X",
    method,
  }

  local stdin_data = nil
  if payload ~= nil then
    table.insert(args, "-H")
    table.insert(args, "Content-Type: application/json")
    table.insert(args, "--data-binary")
    table.insert(args, "@-")
    stdin_data = vim.json.encode(payload)
  end

  table.insert(args, url)
  return args, stdin_data, timeout_ms
end

---@param res table
---@return { ok: boolean, data?: table, error?: string }
local function decode_json_response(res)
  if res.code ~= 0 then
    local msg = res.stderr and vim.trim(res.stderr) or ""
    if msg == "" then
      msg = string.format("curl exited with code %d", res.code)
    end
    return { ok = false, error = msg }
  end

  local raw = vim.trim(res.stdout or "")
  if raw == "" then
    return { ok = true, data = {} }
  end

  local ok, decoded = pcall(vim.json.decode, raw, { luanil = { object = true, array = true } })
  if not ok or type(decoded) ~= "table" then
    return { ok = false, error = "Invalid JSON response from decision endpoint" }
  end

  if decoded.error then
    local err_msg = type(decoded.error) == "table" and (decoded.error.message or vim.json.encode(decoded.error))
      or decoded.error
    return { ok = false, error = tostring(err_msg) }
  end

  return { ok = true, data = decoded }
end

---@param req table
---@param cb fun(res: table)
---@param opts? table
---@return { cancel: fun() }
function M.decide(req, cb, opts)
  req = req or {}
  local base_url = get_transport_opts(opts or req)
  local router_cfg = (Config.options.models and Config.options.models.router) or {}
  local payload = {
    model = req.model or router_cfg.model or "d1-omni:600m",
    input = req.input or "",
    choices = req.choices,
    labels = req.labels,
    schema = req.schema,
  }

  local args, stdin_data = build_curl_args(base_url .. "/decide", "POST", payload, opts or req)
  local t0 = vim.uv.hrtime()
  local cancelled = false

  local proc = vim.system(args, { text = true, stdin = stdin_data }, function(res)
    vim.schedule(function()
      if cancelled then
        return
      end
      local decoded = decode_json_response(res)
      if not decoded.ok then
        cb({ ok = false, error = decoded.error })
        return
      end
      local data = decoded.data or {}
      local latency_ms = data.latency_ms or math.floor(((vim.uv.hrtime() - t0) / 1e6) + 0.5)
      cb({
        ok = true,
        choice = data.choice or data.mode or data.label,
        label = data.label or data.choice,
        labels = type(data.labels) == "table" and data.labels or nil,
        scores = type(data.scores) == "table" and data.scores or nil,
        latency_ms = latency_ms,
        raw = data,
      })
    end)
  end)

  return {
    cancel = function()
      cancelled = true
      pcall(function()
        proc:kill("sigterm")
      end)
    end,
  }
end

---@param cb fun(res: { ok: boolean, status?: string, error?: string })
---@param opts? table
---@return { cancel: fun() }
function M.health(cb, opts)
  local base_url = get_transport_opts(opts)
  local check_opts = vim.tbl_extend("force", opts or {}, { timeout_ms = (opts and opts.timeout_ms) or 2000 })
  local args = build_curl_args(base_url .. "/health", "GET", nil, check_opts)
  local cancelled = false

  local proc = vim.system(args, { text = true }, function(res)
    vim.schedule(function()
      if cancelled then
        return
      end
      local decoded = decode_json_response(res)
      if not decoded.ok then
        cb({ ok = false, error = decoded.error })
        return
      end
      cb({ ok = true, status = decoded.data and decoded.data.status or "ok" })
    end)
  end)

  return {
    cancel = function()
      cancelled = true
      pcall(function()
        proc:kill("sigterm")
      end)
    end,
  }
end

---@param opts? table
---@return { ok: boolean, status?: string, error?: string }
function M.health_sync(opts)
  local base_url = get_transport_opts(opts)
  local check_opts = vim.tbl_extend("force", opts or {}, { timeout_ms = (opts and opts.timeout_ms) or 2000 })
  local args, _, timeout_ms = build_curl_args(base_url .. "/health", "GET", nil, check_opts)
  local res = vim.system(args, { text = true, timeout = timeout_ms }):wait()
  local decoded = decode_json_response(res)
  if not decoded.ok then
    return { ok = false, error = decoded.error }
  end
  return { ok = true, status = decoded.data and decoded.data.status or "ok" }
end

---@param model string
---@param cb? fun(res: { ok: boolean, error?: string })
---@param opts? table
---@return { cancel: fun() }
function M.unload(model, cb, opts)
  local base_url = get_transport_opts(opts)
  local args, stdin_data = build_curl_args(base_url .. "/unload", "POST", {
    model = model,
    keep_alive = 0,
  }, opts)
  local cancelled = false

  local proc = vim.system(args, { text = true, stdin = stdin_data }, function(res)
    vim.schedule(function()
      if cancelled then
        return
      end
      local decoded = decode_json_response(res)
      if cb then
        cb({ ok = decoded.ok, error = decoded.error })
      end
    end)
  end)

  return {
    cancel = function()
      cancelled = true
      pcall(function()
        proc:kill("sigterm")
      end)
    end,
  }
end

---@param _req table
---@param callbacks table
---@return { cancel: fun(), is_active: fun(): boolean }
function M.chat_stream(_req, callbacks)
  if callbacks and callbacks.on_error then
    callbacks.on_error("Provider 'decision' does not support generative chat_stream")
  end
  return {
    cancel = function() end,
    is_active = function()
      return false
    end,
  }
end

---@param _req table
---@param cb fun(res: { ok: boolean, error?: string })
function M.embed(_req, cb)
  cb({ ok = false, error = "Provider 'decision' does not expose an /embed endpoint" })
end

---@param cb fun(res: { ok: boolean, models?: table[], error?: string })
function M.list_models(cb)
  cb({ ok = false, error = "Provider 'decision' does not expose /models" })
end

return M

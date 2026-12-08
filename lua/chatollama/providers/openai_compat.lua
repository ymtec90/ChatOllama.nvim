local Config = require("chatollama.config")

local M = {}

---@param opts? table
---@return string, integer
local function get_transport_opts(opts)
  local compat_cfg = (Config.options.providers and Config.options.providers.openai_compat) or {}
  local base_url = (opts and opts.base_url) or compat_cfg.base_url or "http://127.0.0.1:8080"
  base_url = base_url:gsub("/+$", "")
  local timeout_ms = (opts and opts.timeout_ms) or compat_cfg.timeout_ms or 60000
  return base_url, timeout_ms
end

---@param url string
---@param method "GET"|"POST"
---@param payload? table
---@param opts? table
---@param cb fun(res: { ok: boolean, data?: table, error?: string })
---@return { cancel: fun() }
local function request_json(url, method, payload, opts, cb)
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

  local cancelled = false
  local proc = vim.system(args, { text = true, stdin = stdin_data }, function(res)
    vim.schedule(function()
      if cancelled then
        return
      end
      if res.code ~= 0 then
        local msg = res.stderr and vim.trim(res.stderr) or ""
        if msg == "" then
          msg = string.format("curl exited with code %d", res.code)
        end
        cb({ ok = false, error = msg })
        return
      end
      local body = res.stdout or ""
      if body == "" then
        cb({ ok = true, data = {} })
        return
      end
      local ok, decoded = pcall(vim.json.decode, body, { luanil = { object = true, array = true } })
      if not ok or type(decoded) ~= "table" then
        cb({ ok = false, error = "Invalid JSON response from openai_compat server" })
        return
      end
      if decoded.error then
        local err_msg = type(decoded.error) == "table" and decoded.error.message or decoded.error
        cb({ ok = false, error = tostring(err_msg) })
        return
      end
      cb({ ok = true, data = decoded })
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

---@param req table
---@param callbacks table
---@return { cancel: fun(), is_active: fun(): boolean }
function M.chat_stream(req, callbacks)
  callbacks = callbacks or {}
  local base_url, timeout_ms = get_transport_opts(req)
  local max_time = tostring(math.max(1, math.ceil(timeout_ms / 1000)))

  local payload = {
    model = req.model,
    messages = req.messages or {},
    stream = req.stream ~= false,
  }
  if req.temperature ~= nil then
    payload.temperature = req.temperature
  end
  if req.top_p ~= nil then
    payload.top_p = req.top_p
  end
  if req.max_output_tokens ~= nil then
    payload.max_tokens = req.max_output_tokens
  end

  local line_buffer = ""
  local full_content = {}
  local active = true
  local cancelled = false
  local done_emitted = false
  local error_emitted = false

  local function emit_error(msg)
    if error_emitted or cancelled then
      return
    end
    error_emitted = true
    active = false
    if callbacks.on_error then
      callbacks.on_error(msg)
    end
  end

  local function emit_done()
    if done_emitted or error_emitted or cancelled then
      return
    end
    done_emitted = true
    active = false
    if callbacks.on_done then
      callbacks.on_done({
        content = table.concat(full_content),
        tool_calls = {},
        metrics = {
          eval_count = 0,
          eval_duration = 0,
          prompt_eval_count = 0,
          prompt_eval_duration = 0,
          total_duration = 0,
          tokens_per_second = 0,
        },
      })
    end
  end

  local function process_line(raw_line)
    local line = vim.trim(raw_line:gsub("\r$", ""))
    if line == "" then
      return
    end
    local data_str = line:match("^data:%s*(.*)$") or line
    if data_str == "[DONE]" then
      emit_done()
      return
    end

    local ok, decoded = pcall(vim.json.decode, data_str, { luanil = { object = true, array = true } })
    if not ok or type(decoded) ~= "table" then
      return
    end
    if decoded.error then
      local err_msg = type(decoded.error) == "table" and decoded.error.message or decoded.error
      emit_error(tostring(err_msg))
      return
    end

    local choice = type(decoded.choices) == "table" and decoded.choices[1] or nil
    local delta = type(choice) == "table" and choice.delta or nil
    local msg = delta or (type(choice) == "table" and choice.message or nil)
    local chunk = type(msg) == "table" and msg.content or nil
    if type(chunk) == "string" and chunk ~= "" then
      table.insert(full_content, chunk)
      if callbacks.on_chunk then
        callbacks.on_chunk({ content = chunk, raw = decoded })
      end
    end
  end

  local args = {
    "curl",
    "--silent",
    "--show-error",
    "--no-buffer",
    "--max-time",
    max_time,
    "-X",
    "POST",
    "-H",
    "Content-Type: application/json",
    "--data-binary",
    "@-",
    base_url .. "/v1/chat/completions",
  }

  local proc = vim.system(args, {
    text = true,
    stdin = vim.json.encode(payload),
    stdout = function(err, data)
      if err or not data or cancelled then
        return
      end
      vim.schedule(function()
        if cancelled or error_emitted then
          return
        end
        line_buffer = line_buffer .. data
        while true do
          local nl = line_buffer:find("\n", 1, true)
          if not nl then
            break
          end
          local line = line_buffer:sub(1, nl - 1)
          line_buffer = line_buffer:sub(nl + 1)
          process_line(line)
        end
      end)
    end,
  }, function(res)
    vim.schedule(function()
      if cancelled then
        active = false
        return
      end
      if line_buffer ~= "" then
        local tail = line_buffer
        line_buffer = ""
        process_line(tail)
      end
      if res.code ~= 0 then
        local msg = res.stderr and vim.trim(res.stderr) or ""
        if msg == "" then
          msg = string.format("curl exited with code %d", res.code)
        end
        emit_error(msg)
        return
      end
      emit_done()
    end)
  end)

  return {
    cancel = function()
      cancelled = true
      active = false
      pcall(function()
        proc:kill("sigterm")
      end)
    end,
    is_active = function()
      return active
    end,
  }
end

---@param req table
---@param cb fun(res: { ok: boolean, embeddings?: number[][], model?: string, error?: string })
---@return { cancel: fun() }
function M.embed(req, cb)
  local base_url = get_transport_opts(req)
  return request_json(base_url .. "/v1/embeddings", "POST", { model = req.model, input = req.input }, req, function(res)
    if not res.ok then
      cb({ ok = false, error = res.error })
      return
    end
    local embeddings = {}
    for _, item in ipairs((res.data and res.data.data) or {}) do
      if type(item.embedding) == "table" then
        table.insert(embeddings, item.embedding)
      end
    end
    cb({ ok = true, embeddings = embeddings, model = req.model })
  end)
end

---@param cb fun(res: { ok: boolean, models?: table[], error?: string })
---@param opts? table
---@return { cancel: fun() }
function M.list_models(cb, opts)
  local base_url = get_transport_opts(opts)
  return request_json(base_url .. "/v1/models", "GET", nil, opts, function(res)
    if not res.ok then
      cb({ ok = false, error = res.error })
      return
    end
    local models = {}
    for _, item in ipairs((res.data and res.data.data) or {}) do
      table.insert(models, { name = item.id, size = 0, size_mb = 0 })
    end
    cb({ ok = true, models = models })
  end)
end

---@param cb fun(res: { ok: boolean, models?: table[] })
function M.ps(cb)
  cb({ ok = true, models = {} })
end

---@param _model string
---@param cb fun(res: { ok: boolean, error?: string })
function M.show_model(_model, cb)
  cb({ ok = false, error = "show_model is not supported by openai_compat" })
end

---@param _model string
---@param cb? fun(res: { ok: boolean })
function M.unload(_model, cb)
  if cb then
    cb({ ok = true })
  end
  return { cancel = function() end }
end

---@param cb fun(res: { ok: boolean, models?: table[], running?: table[], error?: string })
---@param opts? table
function M.health(cb, opts)
  M.list_models(function(res)
    if not res.ok then
      cb({ ok = false, error = res.error })
      return
    end
    cb({ ok = true, models = res.models or {}, running = {} })
  end, opts)
end

---@param _req table
---@param cb fun(res: { ok: boolean, error?: string })
function M.decide(_req, cb)
  cb({ ok = false, error = "Provider 'openai_compat' does not expose a dedicated decision endpoint" })
end

return M

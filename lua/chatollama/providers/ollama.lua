local Config = require("chatollama.config")

local M = {}

---@param opts? table
---@return string, integer
local function get_transport_opts(opts)
  local ollama_cfg = (Config.options.providers and Config.options.providers.ollama) or {}
  local base_url = (opts and opts.base_url) or ollama_cfg.base_url or "http://127.0.0.1:11434"
  base_url = base_url:gsub("/+$", "")
  local timeout_ms = (opts and opts.timeout_ms) or ollama_cfg.timeout_ms or 60000
  return base_url, timeout_ms
end

---@param bytes? number
---@return number
local function bytes_to_mb(bytes)
  local n = tonumber(bytes) or 0
  return math.floor((n / (1024 * 1024)) * 10 + 0.5) / 10
end

---@param url string
---@param method "GET"|"POST"
---@param payload? table
---@param opts? table
---@return string[], string?, integer
local function build_curl_json_args(url, method, payload, opts)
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

  local body = res.stdout or ""
  if body == "" then
    return { ok = true, data = {} }
  end

  local ok, decoded = pcall(vim.json.decode, body, { luanil = { object = true, array = true } })
  if not ok or type(decoded) ~= "table" then
    return { ok = false, error = "Invalid JSON response from Ollama" }
  end

  if decoded.error then
    return { ok = false, error = tostring(decoded.error) }
  end

  return { ok = true, data = decoded }
end

---@param url string
---@param method "GET"|"POST"
---@param payload? table
---@param opts? table
---@param cb fun(res: { ok: boolean, data?: table, error?: string })
---@return { cancel: fun() }
local function request_json(url, method, payload, opts, cb)
  local args, stdin_data = build_curl_json_args(url, method, payload, opts)

  local cancelled = false
  local proc = vim.system(args, { text = true, stdin = stdin_data }, function(res)
    vim.schedule(function()
      if cancelled then
        return
      end
      cb(decode_json_response(res))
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

---@param url string
---@param method "GET"|"POST"
---@param payload? table
---@param opts? table
---@return { ok: boolean, data?: table, error?: string }
local function request_json_sync(url, method, payload, opts)
  local args, stdin_data, timeout_ms = build_curl_json_args(url, method, payload, opts)
  local res = vim.system(args, { text = true, stdin = stdin_data, timeout = timeout_ms }):wait()
  return decode_json_response(res)
end

---@param req table
---@param callbacks table
---@return { cancel: fun(), is_active: fun(): boolean }
function M.chat_stream(req, callbacks)
  callbacks = callbacks or {}
  local base_url, timeout_ms = get_transport_opts(req)
  local max_time = tostring(math.max(1, math.ceil(timeout_ms / 1000)))

  local options = {}
  if req.num_thread ~= nil then
    options.num_thread = req.num_thread
  end
  if req.num_batch ~= nil then
    options.num_batch = req.num_batch
  end
  if req.num_ctx ~= nil then
    options.num_ctx = req.num_ctx
  end
  if req.max_output_tokens ~= nil then
    options.num_predict = req.max_output_tokens
  end
  if req.temperature ~= nil then
    options.temperature = req.temperature
  end
  if req.top_p ~= nil then
    options.top_p = req.top_p
  end

  local payload = {
    model = req.model,
    messages = req.messages or {},
    stream = req.stream ~= false,
  }
  if req.keep_alive ~= nil then
    payload.keep_alive = req.keep_alive
  end
  if not vim.tbl_isempty(options) then
    payload.options = options
  end
  if type(req.tools) == "table" and #req.tools > 0 then
    payload.tools = req.tools
  end

  local line_buffer = ""
  local full_content = {}
  local collected_tool_calls = {}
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

  local function process_line(raw_line)
    local line = vim.trim(raw_line:gsub("\r$", ""))
    if line == "" then
      return
    end

    local ok, decoded = pcall(vim.json.decode, line, { luanil = { object = true, array = true } })
    if not ok or type(decoded) ~= "table" then
      return
    end

    if decoded.error then
      emit_error(tostring(decoded.error))
      return
    end

    if type(decoded.message) == "table" then
      local chunk_text = decoded.message.content
      if type(chunk_text) == "string" and chunk_text ~= "" then
        table.insert(full_content, chunk_text)
      end
      local tool_calls = decoded.message.tool_calls
      if type(tool_calls) == "table" and #tool_calls > 0 then
        for _, tc in ipairs(tool_calls) do
          table.insert(collected_tool_calls, tc)
        end
      end
      if callbacks.on_chunk and ((chunk_text and chunk_text ~= "") or (tool_calls and #tool_calls > 0)) then
        callbacks.on_chunk({
          content = chunk_text or "",
          tool_calls = tool_calls,
          raw = decoded,
        })
      end
    end

    if decoded.done == true and not done_emitted and not error_emitted then
      done_emitted = true
      active = false
      local eval_count = tonumber(decoded.eval_count) or 0
      local eval_duration = tonumber(decoded.eval_duration) or 0
      local prompt_eval_count = tonumber(decoded.prompt_eval_count) or 0
      local prompt_eval_duration = tonumber(decoded.prompt_eval_duration) or 0
      local total_duration = tonumber(decoded.total_duration) or 0
      local tps = 0
      if eval_count > 0 and eval_duration > 0 then
        tps = math.floor((eval_count / (eval_duration / 1e9)) * 10 + 0.5) / 10
      end

      if callbacks.on_done then
        callbacks.on_done({
          content = table.concat(full_content),
          tool_calls = collected_tool_calls,
          metrics = {
            eval_count = eval_count,
            eval_duration = eval_duration,
            prompt_eval_count = prompt_eval_count,
            prompt_eval_duration = prompt_eval_duration,
            total_duration = total_duration,
            tokens_per_second = tps,
          },
        })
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
    base_url .. "/api/chat",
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

      if not done_emitted and not error_emitted then
        done_emitted = true
        active = false
        if callbacks.on_done then
          callbacks.on_done({
            content = table.concat(full_content),
            tool_calls = collected_tool_calls,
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
  local payload = {
    model = req.model,
    input = req.input,
  }
  if req.keep_alive ~= nil then
    payload.keep_alive = req.keep_alive
  end

  return request_json(base_url .. "/api/embed", "POST", payload, req, function(res)
    if not res.ok then
      cb({ ok = false, error = res.error })
      return
    end
    local data = res.data or {}
    cb({
      ok = true,
      embeddings = data.embeddings or {},
      model = data.model or req.model,
    })
  end)
end

---@param data table
---@return table[]
local function normalize_tags(data)
  local models = {}
  for _, m in ipairs(data.models or {}) do
    local details = type(m.details) == "table" and m.details or {}
    table.insert(models, {
      name = m.name,
      size = m.size or 0,
      size_mb = bytes_to_mb(m.size),
      family = details.family,
      quantization = details.quantization_level,
      parameter_size = details.parameter_size,
    })
  end
  return models
end

---@param data table
---@return table[]
local function normalize_ps(data)
  local models = {}
  for _, m in ipairs(data.models or {}) do
    table.insert(models, {
      name = m.name,
      size = m.size or 0,
      size_vram = m.size_vram or 0,
      size_mb = bytes_to_mb(m.size),
      expires_at = m.expires_at,
    })
  end
  return models
end

---@param cb fun(res: { ok: boolean, models?: table[], error?: string })
---@param opts? table
---@return { cancel: fun() }
function M.list_models(cb, opts)
  local base_url = get_transport_opts(opts)
  return request_json(base_url .. "/api/tags", "GET", nil, opts, function(res)
    if not res.ok then
      cb({ ok = false, error = res.error })
      return
    end
    cb({ ok = true, models = normalize_tags(res.data or {}) })
  end)
end

---@param opts? table
---@return { ok: boolean, models?: table[], error?: string }
function M.list_models_sync(opts)
  local sync_opts = vim.tbl_extend("force", { timeout_ms = 3000 }, opts or {})
  local base_url = get_transport_opts(sync_opts)
  local res = request_json_sync(base_url .. "/api/tags", "GET", nil, sync_opts)
  if not res.ok then
    return { ok = false, error = res.error }
  end
  return { ok = true, models = normalize_tags(res.data or {}) }
end

---@param cb fun(res: { ok: boolean, models?: table[], error?: string })
---@param opts? table
---@return { cancel: fun() }
function M.ps(cb, opts)
  local base_url = get_transport_opts(opts)
  return request_json(base_url .. "/api/ps", "GET", nil, opts, function(res)
    if not res.ok then
      cb({ ok = false, error = res.error })
      return
    end
    cb({ ok = true, models = normalize_ps(res.data or {}) })
  end)
end

---@param opts? table
---@return { ok: boolean, models?: table[], error?: string }
function M.ps_sync(opts)
  local sync_opts = vim.tbl_extend("force", { timeout_ms = 3000 }, opts or {})
  local base_url = get_transport_opts(sync_opts)
  local res = request_json_sync(base_url .. "/api/ps", "GET", nil, sync_opts)
  if not res.ok then
    return { ok = false, error = res.error }
  end
  return { ok = true, models = normalize_ps(res.data or {}) }
end

---@param model string
---@param cb fun(res: { ok: boolean, info?: table, error?: string })
---@param opts? table
---@return { cancel: fun() }
function M.show_model(model, cb, opts)
  local base_url = get_transport_opts(opts)
  return request_json(base_url .. "/api/show", "POST", { model = model }, opts, function(res)
    if not res.ok then
      cb({ ok = false, error = res.error })
      return
    end
    local data = res.data or {}
    local details = type(data.details) == "table" and data.details or {}
    local context_length = nil
    if type(data.model_info) == "table" then
      for k, v in pairs(data.model_info) do
        if type(k) == "string" and k:match("%.context_length$") and type(v) == "number" then
          context_length = v
          break
        end
      end
    end
    cb({
      ok = true,
      info = {
        model = model,
        family = details.family,
        quantization = details.quantization_level,
        parameter_size = details.parameter_size,
        context_length = context_length,
      },
    })
  end)
end

---@param model string
---@param cb? fun(res: { ok: boolean, error?: string })
---@param opts? table
---@return { cancel: fun() }
function M.unload(model, cb, opts)
  local base_url = get_transport_opts(opts)
  return request_json(
    base_url .. "/api/chat",
    "POST",
    { model = model, messages = {}, keep_alive = 0 },
    opts,
    function(res)
      if cb then
        cb({ ok = res.ok, error = res.error })
      end
    end
  )
end

---@param cb fun(res: { ok: boolean, models?: table[], running?: table[], error?: string })
---@param opts? table
function M.health(cb, opts)
  M.list_models(function(tags_res)
    if not tags_res.ok then
      cb({ ok = false, error = tags_res.error })
      return
    end
    M.ps(function(ps_res)
      if not ps_res.ok then
        cb({ ok = true, models = tags_res.models or {}, running = {}, error = ps_res.error })
        return
      end
      cb({ ok = true, models = tags_res.models or {}, running = ps_res.models or {} })
    end, opts)
  end, opts)
end

---@param _req table
---@param cb fun(res: { ok: boolean, error?: string })
function M.decide(_req, cb)
  cb({ ok = false, error = "Provider 'ollama' does not expose a dedicated decision endpoint" })
end

return M

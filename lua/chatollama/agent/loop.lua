local Config = require("chatollama.config")
local policy = require("chatollama.agent.policy")
local tools = require("chatollama.agent.tools")
local context = require("chatollama.context")
local budget = require("chatollama.context.budget")
local providers = require("chatollama.providers")

local M = {}

local DEFAULT_AGENT_SYSTEM = table.concat({
  "You are ChatOllama Code Agent running inside Neovim on constrained local hardware.",
  "Use only the provided tools when you need workspace files, search, diagnostics, buffer diffs, or shell execution.",
  "Prefer read-only inspection first. Propose edits cleanly with edit_buffer_diff and stop once the task is resolved.",
}, " ")

---@param val any
---@return string
local function canonical_json(val)
  if type(val) ~= "table" then
    return vim.json.encode(val)
  end
  local is_array = vim.islist(val)
  if is_array then
    local parts = {}
    for _, item in ipairs(val) do
      table.insert(parts, canonical_json(item))
    end
    return "[" .. table.concat(parts, ",") .. "]"
  end
  local keys = {}
  for k in pairs(val) do
    table.insert(keys, tostring(k))
  end
  table.sort(keys)
  local parts = {}
  for _, k in ipairs(keys) do
    table.insert(parts, vim.json.encode(k) .. ":" .. canonical_json(val[k]))
  end
  return "{" .. table.concat(parts, ",") .. "}"
end

---@param tc table
---@return string
local function tool_signature(tc)
  return string.format("%s::%s", tostring(tc.name or ""), canonical_json(tc.arguments or {}))
end

---@param raw_args any
---@return table
local function decode_tool_args(raw_args)
  if type(raw_args) == "table" then
    return raw_args
  end
  if type(raw_args) == "string" and vim.trim(raw_args) ~= "" then
    local ok, parsed = pcall(vim.json.decode, raw_args, { luanil = { object = true, array = true } })
    if ok and type(parsed) == "table" then
      return parsed
    end
  end
  return {}
end

---@param raw_calls? table[]
---@param content? string
---@return { name: string, arguments: table }[]
function M.normalize_tool_calls(raw_calls, content)
  local normalized = {}

  if type(raw_calls) == "table" then
    for _, tc in ipairs(raw_calls) do
      if type(tc) == "table" then
        local fn = type(tc["function"]) == "table" and tc["function"] or tc
        local name = fn.name
        if type(name) == "string" and name ~= "" then
          table.insert(normalized, {
            name = name,
            arguments = decode_tool_args(fn.arguments),
          })
        end
      end
    end
  end

  if #normalized > 0 or type(content) ~= "string" then
    return normalized
  end

  -- Tolerant fallback for ~1.7B models emitting JSON tool calls in text
  local trimmed = vim.trim(content)
  local candidate = trimmed:match("^```[%w_-]*\n(.-)\n```$") or trimmed:match("(%b{})")
  if not candidate then
    return normalized
  end

  local ok, parsed = pcall(vim.json.decode, candidate, { luanil = { object = true, array = true } })
  if not ok or type(parsed) ~= "table" then
    return normalized
  end

  local list = vim.islist(parsed) and parsed or { parsed }
  for _, item in ipairs(list) do
    if type(item) == "table" and type(item.name) == "string" and item.name ~= "" then
      table.insert(normalized, {
        name = item.name,
        arguments = decode_tool_args(item.arguments or item.args or item.parameters),
      })
    elseif type(item) == "table" and type(item.tool) == "string" and item.tool ~= "" then
      table.insert(normalized, {
        name = item.tool,
        arguments = decode_tool_args(item.arguments or item.args or item.parameters),
      })
    end
  end

  return normalized
end

---@param prompt string
---@param opts? { mode?: "chat"|"agent"|"edit", tools?: string[] }
---@return { mode: "chat"|"agent"|"edit", tools: string[], level: "A"|"B"|"C" }
function M.route_intent(prompt, opts)
  opts = opts or {}
  local selected_tools = opts.tools or tools.list()
  local mode = opts.mode or "agent"
  local lower = (prompt or ""):lower()

  if not opts.mode and (lower:match("^explain ") or lower:match("^summarize ")) then
    mode = "chat"
  end

  local embed_enabled = Config.options
    and Config.options.models
    and Config.options.models.embed
    and Config.options.models.embed.enabled == true

  return {
    mode = mode,
    tools = selected_tools,
    level = embed_enabled and "B" or "C",
  }
end

---@param prompt string
---@param opts? { mode?: "chat"|"agent"|"edit", tools?: string[], on_transition?: fun(msg: string) }
---@param cb fun(route: { mode: "chat"|"agent"|"edit", tools: string[], level: "A"|"B"|"C" })
---@return { cancel: fun() }
function M.route_intent_async(prompt, opts, cb)
  opts = opts or {}
  local cfg = Config.options or {}
  local dec_cfg = cfg.providers and cfg.providers.decision or {}
  local router_cfg = cfg.models and cfg.models.router or {}

  if dec_cfg.enabled ~= true or router_cfg.enabled ~= true then
    cb(M.route_intent(prompt, opts))
    return { cancel = function() end }
  end

  return providers.decide({
    input = prompt or "",
    choices = { "agent", "chat", "edit" },
    labels = opts.tools or tools.list(),
    on_transition = opts.on_transition,
  }, function(res)
    if not res.ok then
      cb(M.route_intent(prompt, opts))
      return
    end

    local mode = opts.mode
    if not mode and (res.choice == "agent" or res.choice == "chat" or res.choice == "edit") then
      mode = res.choice
    end

    local allowed_set = nil
    if type(opts.tools) == "table" and #opts.tools > 0 then
      allowed_set = {}
      for _, n in ipairs(opts.tools) do
        allowed_set[n] = true
      end
    end

    local filtered_tools = {}
    if type(res.labels) == "table" and #res.labels > 0 then
      for _, name in ipairs(res.labels) do
        if tools.get(name) and (not allowed_set or allowed_set[name]) then
          table.insert(filtered_tools, name)
        end
      end
    end
    if #filtered_tools == 0 then
      filtered_tools = opts.tools or tools.list()
    end

    cb({
      mode = mode or "agent",
      tools = filtered_tools,
      level = "A",
    })
  end)
end

---@class ChatOllamaAgentRunOpts
---@field prompt string
---@field history? table[]
---@field system_prompt? string
---@field max_steps? integer
---@field temperature? number
---@field max_output_tokens? integer
---@field tools? string[]
---@field workspace_root? string
---@field bufnr? integer
---@field confirm_shell? fun(cmd: string, cwd: string, cb: fun(ok: boolean))
---@field open_diff? (fun(spec: table): table?)
---@field on_diff_session? fun(session: table)
---@field on_transition? fun(msg: string)

---@param opts ChatOllamaAgentRunOpts
---@param callbacks? table
---@return { cancel: fun(), is_active: fun(): boolean }
function M.run(opts, callbacks)
  opts = opts or {}
  callbacks = callbacks or {}

  if vim.tbl_isempty(Config.options) then
    Config.setup()
  end

  local cfg = Config.options
  local inf = cfg.inference or {}
  local num_ctx = inf.num_ctx or 4096
  local max_output_tokens = opts.max_output_tokens or inf.max_output_tokens or 768
  local max_steps = math.max(1, math.floor(tonumber(opts.max_steps or (cfg.agent and cfg.agent.max_steps)) or 5))
  local workspace_root = policy.get_workspace_root(opts)

  local system_prompt = opts.system_prompt or DEFAULT_AGENT_SYSTEM
  local history = vim.deepcopy(opts.history or {})
  table.insert(history, { role = "user", content = opts.prompt or "" })

  local active = true
  local cancelled = false
  local step = 0
  local current_stream = nil
  local seen_signatures = {}
  local tool_history = {}
  local last_metrics = nil
  local tool_schemas = nil
  local tools_tokens = 0
  local active_role = "agent"
  local context_blocks = {}

  local tool_ctx = {
    workspace_root = workspace_root,
    config = cfg,
    confirm_shell = opts.confirm_shell,
    open_diff = opts.open_diff,
    on_diff_session = opts.on_diff_session,
  }

  local function finish_done(content, reason)
    if not active then
      return
    end
    active = false
    current_stream = nil
    if callbacks.on_done then
      callbacks.on_done({
        content = content or "",
        reason = reason or "completed",
        steps = step,
        tool_history = tool_history,
        metrics = last_metrics,
      })
    end
  end

  local function fail(err)
    if not active then
      return
    end
    active = false
    current_stream = nil
    if callbacks.on_error then
      callbacks.on_error(tostring(err))
    end
  end

  local run_step

  ---@param calls { name: string, arguments: table }[]
  ---@param assistant_text string
  local function execute_calls(calls, assistant_text)
    local idx = 1

    local function next_call()
      if cancelled or not active then
        return
      end

      if idx > #calls then
        if step >= max_steps then
          local summary = assistant_text ~= "" and assistant_text
            or string.format("Agent stopped after reaching max_steps (%d).", max_steps)
          finish_done(summary, "max_steps")
          return
        end
        run_step()
        return
      end

      local tc = calls[idx]
      idx = idx + 1

      local sig = tool_signature(tc)
      if seen_signatures[sig] then
        finish_done(
          string.format("Agent stopped: repeated identical tool call detected (%s).", tc.name),
          "repeated_tool_call"
        )
        return
      end
      seen_signatures[sig] = true

      if callbacks.on_tool_call then
        callbacks.on_tool_call(tc)
      end

      tools.execute(tc.name, tc.arguments, tool_ctx, function(res)
        if cancelled or not active then
          return
        end
        table.insert(tool_history, { call = tc, result = res })
        if callbacks.on_tool_result then
          callbacks.on_tool_result(tc, res)
        end

        if res.ok and (tc.name == "edit_buffer_diff" or tc.name == "run_shell") then
          for sig_key in pairs(seen_signatures) do
            if
              vim.startswith(sig_key, "read_file::")
              or vim.startswith(sig_key, "search_grep::")
              or vim.startswith(sig_key, "list_files::")
              or vim.startswith(sig_key, "diagnostics_lsp::")
            then
              seen_signatures[sig_key] = nil
            end
          end
        end

        local obs = res.ok and (res.content or "ok") or ("ERROR: " .. tostring(res.error or "tool failed"))
        table.insert(history, {
          role = "tool",
          name = tc.name,
          content = obs,
        })

        next_call()
      end)
    end

    next_call()
  end

  run_step = function()
    if cancelled or not active then
      return
    end

    if step >= max_steps then
      finish_done(string.format("Agent stopped after reaching max_steps (%d).", max_steps), "max_steps")
      return
    end

    local packed = budget.pack({
      num_ctx = num_ctx,
      max_output_tokens = max_output_tokens,
      system = system_prompt,
      tools_tokens = tools_tokens,
      context_blocks = context_blocks,
      history = history,
    })

    step = step + 1
    if callbacks.on_step then
      callbacks.on_step(step, max_steps, packed.stats)
    end

    current_stream = providers.chat_stream(active_role, {
      messages = packed.messages,
      tools = tool_schemas,
      temperature = opts.temperature,
      max_output_tokens = opts.max_output_tokens,
    }, {
      on_transition = callbacks.on_transition or opts.on_transition,
      on_chunk = callbacks.on_chunk,
      on_error = function(err)
        fail(err)
      end,
      on_done = function(res)
        if cancelled or not active then
          return
        end
        last_metrics = res.metrics
        local content = res.content or ""
        local calls = M.normalize_tool_calls(res.tool_calls, content)

        local assistant_msg = { role = "assistant", content = content }
        if #calls > 0 then
          assistant_msg.tool_calls = calls
        end
        table.insert(history, assistant_msg)

        if #calls == 0 then
          finish_done(content, "completed")
          return
        end

        execute_calls(calls, content)
      end,
    })
  end

  local transition_cb = callbacks.on_transition or opts.on_transition
  current_stream = M.route_intent_async(opts.prompt, {
    tools = opts.tools,
    on_transition = transition_cb,
  }, function(route)
    if cancelled or not active then
      return
    end
    if route.mode == "chat" then
      active_role = "chat"
      tool_schemas = nil
      tools_tokens = 0
    else
      active_role = route.mode == "edit" and "edit" or "agent"
      tool_schemas = tools.schemas(route.tools)
      local ok_json, schemas_json = pcall(vim.json.encode, tool_schemas)
      tools_tokens = ok_json and budget.estimate_tokens(schemas_json) or 120
    end

    current_stream = context.build_context_blocks_async(opts.prompt, {
      bufnr = opts.bufnr,
      workspace_root = workspace_root,
      on_transition = transition_cb,
    }, function(blocks)
      if cancelled or not active then
        return
      end
      context_blocks = blocks
      run_step()
    end)
  end)

  return {
    cancel = function()
      cancelled = true
      active = false
      if current_stream and current_stream.cancel then
        current_stream.cancel()
      end
      current_stream = nil
    end,
    is_active = function()
      return active and not cancelled
    end,
  }
end

return M

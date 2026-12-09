local M = {}

local CHARS_PER_TOKEN = 4

---@param text? string
---@return integer
function M.estimate_tokens(text)
  if type(text) ~= "string" or text == "" then
    return 0
  end
  return math.ceil(#text / CHARS_PER_TOKEN)
end

---@param text? string
---@param max_bytes integer
---@param marker? string
---@return string, boolean
function M.truncate_head_tail(text, max_bytes, marker)
  if type(text) ~= "string" then
    return "", false
  end
  local limit = math.max(0, math.floor(max_bytes or 0))
  if #text <= limit then
    return text, false
  end
  if limit == 0 then
    return "", true
  end

  local sep = marker or "\n...[truncated]...\n"
  if limit <= #sep + 8 then
    return text:sub(1, limit), true
  end

  local remaining = limit - #sep
  local head_len = math.floor(remaining * 0.45)
  local tail_len = remaining - head_len
  local head = text:sub(1, head_len)
  local tail = text:sub(#text - tail_len + 1)
  return head .. sep .. tail, true
end

---@param text? string
---@param max_tokens integer
---@param opts? { head_tail?: boolean, marker?: string }
---@return string, boolean
function M.truncate_tokens(text, max_tokens, opts)
  opts = opts or {}
  if type(text) ~= "string" or text == "" then
    return "", false
  end
  local limit_tokens = math.max(0, math.floor(max_tokens or 0))
  if limit_tokens == 0 then
    return "", true
  end
  local max_chars = limit_tokens * CHARS_PER_TOKEN
  if #text <= max_chars then
    return text, false
  end
  if opts.head_tail then
    return M.truncate_head_tail(text, max_chars, opts.marker)
  end
  local marker = opts.marker or "\n...[truncated]"
  if max_chars <= #marker + 4 then
    return text:sub(1, max_chars), true
  end
  return text:sub(1, max_chars - #marker) .. marker, true
end

---@param num_ctx? integer
---@param max_output_tokens? integer
---@return { num_ctx: integer, system: integer, context: integer, history: integer, output: integer }
function M.allocate(num_ctx, max_output_tokens)
  local ctx = math.max(512, math.floor(tonumber(num_ctx) or 4096))
  local out_req = math.max(64, math.floor(tonumber(max_output_tokens) or 768))
  local output = math.min(out_req, math.floor(ctx * 0.25))
  local system = math.floor(ctx * 0.20)
  local context = math.floor(ctx * 0.40)
  local history = math.max(64, ctx - output - system - context)

  return {
    num_ctx = ctx,
    system = system,
    context = context,
    history = history,
    output = output,
  }
end

---@param msg table
---@return integer
local function estimate_message_tokens(msg)
  local total = M.estimate_tokens(msg.content) + 4
  if type(msg.tool_calls) == "table" and #msg.tool_calls > 0 then
    local ok, encoded = pcall(vim.json.encode, msg.tool_calls)
    if ok and type(encoded) == "string" then
      total = total + M.estimate_tokens(encoded)
    end
  end
  return total
end

---@param spec table
---@return { messages: table[], stats: table }
function M.pack(spec)
  spec = spec or {}
  local alloc = M.allocate(spec.num_ctx, spec.max_output_tokens)
  local tools_tokens = math.max(0, math.floor(tonumber(spec.tools_tokens) or 0))
  local sys_budget = math.max(64, alloc.system - tools_tokens)

  local messages = {}
  local system_tokens = tools_tokens
  local truncated_blocks = 0

  if type(spec.system) == "string" and vim.trim(spec.system) ~= "" then
    local sys_text, was_trunc = M.truncate_tokens(spec.system, sys_budget)
    if was_trunc then
      truncated_blocks = truncated_blocks + 1
    end
    system_tokens = system_tokens + M.estimate_tokens(sys_text)
    table.insert(messages, { role = "system", content = sys_text })
  end

  local context_parts = {}
  local context_tokens = 0
  local blocks = type(spec.context_blocks) == "table" and spec.context_blocks or {}
  local remaining_ctx = alloc.context

  for _, block in ipairs(blocks) do
    if remaining_ctx <= 16 then
      truncated_blocks = truncated_blocks + 1
      break
    end
    local label = type(block) == "table" and block.label or nil
    local body = type(block) == "table" and block.content or tostring(block)
    local text = label and (string.format("[%s]\n%s", label, body)) or body
    local tok = M.estimate_tokens(text)
    if tok <= remaining_ctx then
      table.insert(context_parts, text)
      context_tokens = context_tokens + tok
      remaining_ctx = remaining_ctx - tok
    else
      local clipped, _ = M.truncate_tokens(text, remaining_ctx, { head_tail = true })
      if clipped ~= "" then
        table.insert(context_parts, clipped)
        local clipped_tok = M.estimate_tokens(clipped)
        context_tokens = context_tokens + clipped_tok
        remaining_ctx = math.max(0, remaining_ctx - clipped_tok)
      end
      truncated_blocks = truncated_blocks + 1
    end
  end

  local history = type(spec.history) == "table" and spec.history or {}
  local kept_history = {}
  local history_tokens = 0
  local dropped_history = 0

  local raw_user_prompt = type(spec.user_prompt) == "string" and spec.user_prompt or nil
  local max_total_sans_sys_ctx = math.max(32, alloc.num_ctx - alloc.output - system_tokens - context_tokens)
  local user_prompt = raw_user_prompt
  local user_tokens = 0
  if user_prompt and user_prompt ~= "" then
    local user_cap = math.max(32, (#history == 0) and max_total_sans_sys_ctx or (alloc.history + remaining_ctx))
    user_prompt = select(1, M.truncate_tokens(user_prompt, user_cap, { head_tail = true }))
    user_tokens = M.estimate_tokens(user_prompt)
  end

  local effective_history_limit = math.max(0, alloc.history - user_tokens)
  for i = #history, 1, -1 do
    local msg = history[i]
    local mtok = estimate_message_tokens(msg)
    if history_tokens + mtok <= effective_history_limit then
      table.insert(kept_history, 1, vim.deepcopy(msg))
      history_tokens = history_tokens + mtok
    else
      dropped_history = dropped_history + i
      break
    end
  end

  -- Guarantee the most recent prompt/turn is preserved (truncated if oversized)
  if #kept_history == 0 and #history > 0 and (not user_prompt or user_prompt == "") then
    local latest = vim.deepcopy(history[#history])
    local fallback_cap = math.max(32, alloc.history + remaining_ctx)
    if type(latest.content) == "string" and M.estimate_tokens(latest.content) > fallback_cap then
      latest.content = select(1, M.truncate_tokens(latest.content, fallback_cap, { head_tail = true }))
    end
    table.insert(kept_history, latest)
    history_tokens = estimate_message_tokens(latest)
    dropped_history = math.max(0, #history - 1)
  end

  for _, msg in ipairs(kept_history) do
    table.insert(messages, msg)
  end

  if #context_parts > 0 then
    local ctx_msg = "Relevant workspace context:\n\n" .. table.concat(context_parts, "\n\n")
    if user_prompt and user_prompt ~= "" then
      table.insert(messages, { role = "user", content = ctx_msg .. "\n\n---\n\n" .. user_prompt })
    else
      local attached = false
      for i = #messages, 1, -1 do
        if messages[i].role == "user" then
          messages[i].content = ctx_msg .. "\n\n---\n\n" .. (messages[i].content or "")
          attached = true
          break
        end
      end
      if not attached then
        table.insert(messages, { role = "system", content = ctx_msg })
      end
    end
  elseif user_prompt and user_prompt ~= "" then
    table.insert(messages, { role = "user", content = user_prompt })
  end

  local total_tokens = system_tokens + context_tokens + history_tokens + user_tokens
  return {
    messages = messages,
    stats = {
      num_ctx = alloc.num_ctx,
      output_reserve = alloc.output,
      system_tokens = system_tokens,
      context_tokens = context_tokens,
      history_tokens = history_tokens + user_tokens,
      total_tokens = total_tokens,
      dropped_history = dropped_history,
      truncated_blocks = truncated_blocks,
      budgets = alloc,
    },
  }
end

return M

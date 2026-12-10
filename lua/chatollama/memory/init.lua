local Config = require("chatollama.config")
local policy = require("chatollama.agent.policy")

local M = {}

---@param path string
---@return string
local function basename_slug(path)
  local base = vim.fs.basename(path)
  if not base or base == "" or base == "/" then
    return "root"
  end
  local slug = base:gsub("[^%w_%-]", "_")
  return slug ~= "" and slug or "workspace"
end

---@param workspace_root? string
---@param opts? { storage?: "data"|"workspace", data_dir?: string }
---@return string
function M.session_path(workspace_root, opts)
  opts = opts or {}
  local root = policy.get_workspace_root({ workspace_root = workspace_root })
  local mem_cfg = (Config.options and Config.options.memory) or {}
  local storage = opts.storage or mem_cfg.storage or "data"

  if storage == "workspace" then
    return root .. "/.chatollama/history.json"
  end

  local env_dir = vim.env.CHATOLLAMA_DATA_DIR
  local default_dir = (type(env_dir) == "string" and env_dir ~= "") and env_dir
    or (vim.fn.stdpath("data") .. "/chatollama/sessions")
  local data_dir = opts.data_dir or default_dir
  local hash = vim.fn.sha256(root):sub(1, 16)
  return string.format("%s/%s_%s.json", data_dir:gsub("/+$", ""), basename_slug(root), hash)
end

---@param messages? table[]
---@param cfg? table
---@return table[]
function M.trim(messages, cfg)
  cfg = cfg or Config.options or {}
  local mem_cfg = cfg.memory or {}
  local max_messages = math.max(1, math.floor(tonumber(mem_cfg.max_messages) or 10))
  local compress_chars = math.max(512, math.floor(tonumber(mem_cfg.compress_chars) or 12000))

  local clean = {}
  for _, m in ipairs(messages or {}) do
    if
      type(m) == "table"
      and (m.role == "user" or m.role == "assistant")
      and type(m.content) == "string"
      and m.content ~= ""
    then
      table.insert(clean, { role = m.role, content = m.content })
    end
  end

  while #clean > max_messages do
    table.remove(clean, 1)
  end

  local total_chars = 0
  for _, m in ipairs(clean) do
    total_chars = total_chars + #m.content
  end

  while total_chars > compress_chars and #clean > 2 do
    local removed = table.remove(clean, 1)
    total_chars = total_chars - #removed.content
  end

  return clean
end

---@param filepath string
---@return string?
local function read_raw(filepath)
  local fd = io.open(filepath, "r")
  if not fd then
    return nil
  end
  local content = fd:read("*a")
  fd:close()
  return content
end

---@param filepath string
---@param content string
---@return boolean, string?
local function write_atomic(filepath, content)
  vim.fn.mkdir(vim.fn.fnamemodify(filepath, ":h"), "p")
  local tmp = filepath .. ".tmp." .. tostring(vim.uv.hrtime())
  local fd, err = io.open(tmp, "w")
  if fd then
    fd:write(content)
    fd:close()
    local ok = pcall(vim.uv.fs_rename, tmp, filepath)
    if ok then
      return true, nil
    end
    pcall(os.remove, tmp)
  end

  local fallback_fd, ferr = io.open(filepath, "w")
  if not fallback_fd then
    return false, tostring(err or ferr)
  end
  fallback_fd:write(content)
  fallback_fd:close()
  return true, nil
end

---@param workspace_root? string
---@param opts? { storage?: "data"|"workspace", data_dir?: string, import_pm_agent_history?: boolean }
---@return table?, { source: "session"|"pm_agent"|"none", path?: string, imported?: integer }
function M.load(workspace_root, opts)
  opts = opts or {}
  local root = policy.get_workspace_root({ workspace_root = workspace_root })
  local path = M.session_path(root, opts)
  local raw = read_raw(path)
  if raw and raw ~= "" then
    local ok, parsed = pcall(vim.json.decode, raw, { luanil = { object = true, array = true } })
    if ok and type(parsed) == "table" and type(parsed.messages) == "table" then
      parsed.messages = M.trim(parsed.messages)
      return parsed, { source = "session", path = path }
    end
  end

  local mem_cfg = (Config.options and Config.options.memory) or {}
  local allow_import = opts.import_pm_agent_history
  if allow_import == nil then
    allow_import = mem_cfg.import_pm_agent_history ~= false
  end

  if allow_import then
    local legacy_path = root .. "/.pm-agent-history.json"
    local legacy_raw = read_raw(legacy_path)
    if legacy_raw and legacy_raw ~= "" then
      local ok, parsed = pcall(vim.json.decode, legacy_raw, { luanil = { object = true, array = true } })
      if ok and type(parsed) == "table" and vim.islist(parsed) then
        local trimmed = M.trim(parsed)
        if #trimmed > 0 then
          return {
            version = 1,
            workspace = root,
            updated_at = os.time(),
            persona = nil,
            mode = "chat",
            summary = nil,
            messages = trimmed,
          }, { source = "pm_agent", path = legacy_path, imported = #trimmed }
        end
      end
    end
  end

  return nil, { source = "none", path = path }
end

---@param session table
---@param workspace_root? string
---@param opts? { storage?: "data"|"workspace", data_dir?: string }
---@return boolean, string?
function M.save(session, workspace_root, opts)
  local root = policy.get_workspace_root({ workspace_root = workspace_root })
  local path = M.session_path(root, opts)
  local payload = {
    version = 1,
    workspace = root,
    updated_at = os.time(),
    persona = type(session.persona) == "string" and session.persona ~= "" and session.persona or vim.NIL,
    mode = session.mode == "agent" and "agent" or "chat",
    summary = type(session.summary) == "string" and session.summary ~= "" and session.summary or vim.NIL,
    messages = M.trim(session.messages),
  }

  local ok_enc, encoded = pcall(vim.json.encode, payload)
  if not ok_enc or type(encoded) ~= "string" then
    return false, "Failed to encode session JSON"
  end

  local ok_write, err = write_atomic(path, encoded)
  if not ok_write then
    return false, err
  end
  return true, path
end

---@param workspace_root? string
---@param opts? { storage?: "data"|"workspace", data_dir?: string }
---@return boolean
function M.clear(workspace_root, opts)
  local path = M.session_path(workspace_root, opts)
  if vim.fn.filereadable(path) == 1 then
    return os.remove(path) == true
  end
  return true
end

---@param workspace_root? string
---@param opts? { storage?: "data"|"workspace", data_dir?: string }
---@return boolean, integer|string
function M.import_pm_agent(workspace_root, opts)
  local root = policy.get_workspace_root({ workspace_root = workspace_root })
  local legacy_path = root .. "/.pm-agent-history.json"
  local raw = read_raw(legacy_path)
  if not raw or raw == "" then
    return false, string.format("No .pm-agent-history.json found in %s", root)
  end

  local ok, parsed = pcall(vim.json.decode, raw, { luanil = { object = true, array = true } })
  if not ok or type(parsed) ~= "table" or not vim.islist(parsed) then
    return false, "Invalid JSON array in .pm-agent-history.json"
  end

  local imported_msgs = M.trim(parsed)
  if #imported_msgs == 0 then
    return false, "No valid messages in .pm-agent-history.json"
  end

  local existing = M.load(root, vim.tbl_extend("force", opts or {}, { import_pm_agent_history = false }))
  local merged = {}
  if existing and type(existing.messages) == "table" then
    for _, m in ipairs(existing.messages) do
      table.insert(merged, m)
    end
  end
  for _, m in ipairs(imported_msgs) do
    table.insert(merged, m)
  end

  local next_session = existing or { version = 1, workspace = root, mode = "chat" }
  next_session.messages = M.trim(merged)
  local saved_ok, err = M.save(next_session, root, opts)
  if not saved_ok then
    return false, err or "Failed to save imported session"
  end
  return true, #imported_msgs
end

---@param session table
---@param dest_path? string
---@return string, string?
function M.export_markdown(session, dest_path)
  session = session or {}
  local lines = {
    "# ChatOllama Session Transcript",
    "",
    "- **Workspace:** `" .. tostring(session.workspace or vim.fn.getcwd()) .. "`",
    "- **Persona:** `" .. tostring(session.persona or "default") .. "`",
    "- **Mode:** `" .. tostring(session.mode or "chat") .. "`",
    "",
  }

  if type(session.summary) == "string" and vim.trim(session.summary) ~= "" then
    table.insert(lines, "## Compacted Summary")
    table.insert(lines, "")
    table.insert(lines, session.summary)
    table.insert(lines, "")
  end

  table.insert(lines, "## Conversation")
  for _, msg in ipairs(session.messages or {}) do
    local header = msg.role == "user" and "### User" or "### Assistant"
    table.insert(lines, "")
    table.insert(lines, header)
    table.insert(lines, "")
    table.insert(lines, tostring(msg.content or ""))
  end

  local md = table.concat(lines, "\n") .. "\n"
  if type(dest_path) == "string" and vim.trim(dest_path) ~= "" then
    local ok, err = write_atomic(dest_path, md)
    if not ok then
      return md, err
    end
  end
  return md, nil
end

---@param older table[]
---@param prev_summary? string
---@return string
function M.compact_offline(older, prev_summary)
  local bullets = {}
  if type(prev_summary) == "string" and vim.trim(prev_summary) ~= "" then
    table.insert(bullets, vim.trim(prev_summary))
  end

  for _, msg in ipairs(older or {}) do
    if type(msg) == "table" and type(msg.content) == "string" then
      local one_line = vim.trim(msg.content):gsub("%s+", " ")
      if #one_line > 140 then
        one_line = one_line:sub(1, 137) .. "..."
      end
      if one_line ~= "" then
        table.insert(bullets, string.format("- [%s] %s", tostring(msg.role or "msg"), one_line))
      end
    end
  end

  local combined = table.concat(bullets, "\n")
  if #combined > 1200 then
    combined = combined:sub(1, 1197) .. "..."
  end
  return combined
end

---@param messages table[]
---@param opts? { keep_recent?: integer, prev_summary?: string, offline?: boolean, on_transition?: fun(msg: string) }
---@param cb fun(res: { ok: boolean, summary: string, messages: table[], mode: "llm"|"offline" })
---@return { cancel: fun() }
function M.compact(messages, opts, cb)
  opts = opts or {}
  local keep_recent = math.max(1, math.floor(tonumber(opts.keep_recent) or 2))
  local list = M.trim(messages)

  if #list <= keep_recent then
    cb({
      ok = true,
      summary = opts.prev_summary or "",
      messages = list,
      mode = "offline",
    })
    return { cancel = function() end }
  end

  local split_idx = #list - keep_recent
  local older = vim.list_slice(list, 1, split_idx)
  local recent = vim.list_slice(list, split_idx + 1, #list)

  if opts.offline == true then
    cb({
      ok = true,
      summary = M.compact_offline(older, opts.prev_summary),
      messages = recent,
      mode = "offline",
    })
    return { cancel = function() end }
  end

  local transcript = {}
  if type(opts.prev_summary) == "string" and vim.trim(opts.prev_summary) ~= "" then
    table.insert(transcript, "Prior summary:\n" .. opts.prev_summary)
  end
  for _, m in ipairs(older) do
    table.insert(transcript, string.format("%s: %s", tostring(m.role), tostring(m.content)))
  end

  local providers = require("chatollama.providers")
  return providers.chat_stream("chat", {
    messages = {
      {
        role = "system",
        content = "Summarize the key architectural decisions, constraints, and open tasks concisely in <= 8 bullet points.",
      },
      {
        role = "user",
        content = table.concat(transcript, "\n\n"),
      },
    },
    max_output_tokens = 256,
    temperature = 0.1,
  }, {
    on_transition = opts.on_transition,
    on_done = function(res)
      local text = vim.trim((res and res.content) or "")
      if text == "" then
        text = M.compact_offline(older, opts.prev_summary)
        cb({ ok = true, summary = text, messages = recent, mode = "offline" })
        return
      end
      cb({ ok = true, summary = text, messages = recent, mode = "llm" })
    end,
    on_error = function()
      cb({
        ok = true,
        summary = M.compact_offline(older, opts.prev_summary),
        messages = recent,
        mode = "offline",
      })
    end,
  })
end

return M

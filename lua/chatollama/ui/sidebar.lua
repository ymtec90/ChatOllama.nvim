local Config = require("chatollama.config")
local providers = require("chatollama.providers")
local winbar = require("chatollama.ui.winbar")

local M = {}

---@type {
---  chat_buf: integer?,
---  chat_win: integer?,
---  input_buf: integer?,
---  input_win: integer?,
---  source_buf: integer?,
---  layout: "sidebar"|"float",
---  mode: "chat"|"agent",
---  messages: table[],
---  history: string[],
---  history_idx: integer,
---  active_stream: { cancel: fun(), is_active: fun(): boolean }?,
---  streaming_header_written: boolean,
---  status: string?,
---  last_metrics: table?,
---  last_ctx_used: integer?,
---  last_ram_mb: number?,
---  persona_id: string?,
---  persona_prompt: string?,
---  session_summary: string?,
---  session_loaded: boolean,
---  workspace_root: string?,
---}
local state = {
  chat_buf = nil,
  chat_win = nil,
  input_buf = nil,
  input_win = nil,
  source_buf = nil,
  layout = "sidebar",
  mode = "chat",
  messages = {},
  history = {},
  history_idx = 0,
  active_stream = nil,
  streaming_header_written = false,
  status = nil,
  last_metrics = nil,
  last_ctx_used = nil,
  last_ram_mb = nil,
  persona_id = nil,
  persona_prompt = nil,
  session_summary = nil,
  session_loaded = false,
  workspace_root = nil,
}

local COMPLETE_SUGGESTIONS = {
  "@basket",
  "@file:",
  "@buffer",
  "@selection",
  "@lsp",
  "@diagnostics",
  "@project",
  "@search:",
  "/basket",
  "/persona",
  "/compact",
  "/save",
  "/clear",
  "/stop",
  "/agent",
  "/chat",
  "/preset",
}

local INPUT_AUGROUP = "ChatOllamaSidebarInput"

---@param findstart integer
---@param base string
---@return integer|string[]
function M.omnifunc(findstart, base)
  if findstart == 1 then
    local line = vim.api.nvim_get_current_line()
    local col = vim.api.nvim_win_get_cursor(0)[2]
    local before = line:sub(1, col)
    local start_idx = before:match("()[/@][%w_%-.:]*$")
    if start_idx then
      return start_idx - 1
    end
    return -3
  end
  return M.complete_input(base)
end
---@return string[]
---@param prefix? string
function M.complete_input(prefix)
  prefix = prefix or ""
  local candidates = vim.deepcopy(COMPLETE_SUGGESTIONS)
  local ok_ext, ext = pcall(require, "chatollama.extensions")
  if ok_ext and type(ext.list_context_tokens) == "function" then
    for _, tok in ipairs(ext.list_context_tokens()) do
      table.insert(candidates, tok)
    end
  end
  if prefix == "" then
    return candidates
  end
  local out = {}
  for _, item in ipairs(candidates) do
    if vim.startswith(item, prefix) then
      table.insert(out, item)
    end
  end
  return out
end

---@return table
function M.get_state()
  return state
end

---@return boolean
function M.is_open()
  return state.chat_win ~= nil
    and vim.api.nvim_win_is_valid(state.chat_win)
    and state.input_win ~= nil
    and vim.api.nvim_win_is_valid(state.input_win)
end

---@return integer
local function estimate_ctx_tokens()
  local chars = 0
  for _, m in ipairs(state.messages) do
    chars = chars + #(m.content or "")
  end
  return math.floor(chars / 4)
end

---@param extra? table
function M.update_winbar(extra)
  extra = extra or {}
  local cfg = Config.options or {}
  local inf = cfg.inference or {}
  local role = state.mode == "agent" and "agent" or "chat"
  local model_cfg = (cfg.models and cfg.models[role]) or {}

  if extra.ctx_used ~= nil then
    state.last_ctx_used = extra.ctx_used
  end
  if extra.ram_mb ~= nil then
    state.last_ram_mb = extra.ram_mb
  end

  local resolved_ram_mb = extra.ram_mb
    or state.last_ram_mb
    or (providers.state and providers.state.last_resident_ram_mb)

  local loaded_basket = package.loaded["chatollama.context.basket"]
  local basket_count = extra.basket_count
  if basket_count == nil and loaded_basket and type(loaded_basket.count) == "function" then
    basket_count = loaded_basket.count({ workspace_root = state.workspace_root })
  end

  winbar.apply(state.chat_win, {
    preset = cfg.preset or Config.active_preset,
    persona = extra.persona ~= nil and extra.persona or state.persona_id,
    role = role,
    model = extra.model or model_cfg.model,
    ctx_used = extra.ctx_used or state.last_ctx_used or estimate_ctx_tokens(),
    ctx_max = inf.num_ctx or 4096,
    tokens_per_second = extra.tokens_per_second or (state.last_metrics and state.last_metrics.tokens_per_second),
    ram_gb = extra.ram_gb,
    ram_mb = resolved_ram_mb,
    basket_count = basket_count,
    status = extra.status ~= nil and extra.status or state.status,
  })
end

---@param raw_body? string
---@return string
local function strip_persona_placeholder(raw_body)
  local s = vim.trim(raw_body or "")
  s = s:gsub("\n+[A-Za-z%s/%-]+:\n+{{input}}%s*$", "")
  s = s:gsub("\n*{{input}}%s*$", "")
  return vim.trim(s)
end

---@param id? string
---@param opts? { silent?: boolean }
---@return boolean, string?
function M.set_persona(id, opts)
  opts = opts or {}
  if not id or vim.trim(id) == "" or vim.trim(id) == "clear" then
    state.persona_id = nil
    state.persona_prompt = nil
    M.update_winbar({ persona = "" })
    return true, nil
  end

  local pid = vim.trim(id)
  local tpl = require("chatollama.prompts").get(pid)
  if tpl and type(tpl.body) == "string" then
    state.persona_id = pid
    state.persona_prompt = strip_persona_placeholder(tpl.body)
    if tpl.meta and tpl.meta.mode == "agent" then
      state.mode = "agent"
    end
    M.update_winbar({ persona = pid })
    return true, pid
  end

  local ext_persona = require("chatollama.extensions").get_persona(pid)
  if ext_persona then
    state.persona_id = pid
    state.persona_prompt = strip_persona_placeholder(ext_persona.system_prompt)
    if ext_persona.mode == "agent" then
      state.mode = "agent"
    end
    M.update_winbar({ persona = pid })
    return true, pid
  end

  if not opts.silent then
    vim.notify(string.format("ChatOllama persona '%s' not found", pid), vim.log.levels.WARN)
  end
  return false, string.format("Persona '%s' not found", pid)
end

---@return string?
function M.get_persona()
  return state.persona_id
end

---@return string?
local function build_effective_system(explicit_system)
  local parts = {}
  if type(state.persona_prompt) == "string" and state.persona_prompt ~= "" then
    table.insert(parts, state.persona_prompt)
  end
  if type(state.session_summary) == "string" and state.session_summary ~= "" then
    table.insert(parts, "Previous session summary:\n" .. state.session_summary)
  end
  if type(explicit_system) == "string" and vim.trim(explicit_system) ~= "" then
    table.insert(parts, vim.trim(explicit_system))
  end
  if #parts == 0 then
    return nil
  end
  return table.concat(parts, "\n\n")
end

---@param text? string
function M.set_status(text)
  state.status = text
  M.update_winbar({ status = text })
end

---@param lines string[]
local function append_chat_lines(lines)
  if not state.chat_buf or not vim.api.nvim_buf_is_valid(state.chat_buf) then
    return
  end
  local was_mod = vim.api.nvim_get_option_value("modifiable", { buf = state.chat_buf })
  vim.api.nvim_set_option_value("modifiable", true, { buf = state.chat_buf })

  local cur_count = vim.api.nvim_buf_line_count(state.chat_buf)
  local first_line = vim.api.nvim_buf_get_lines(state.chat_buf, 0, 1, false)[1]
  if cur_count == 1 and first_line == "" then
    vim.api.nvim_buf_set_lines(state.chat_buf, 0, 1, false, lines)
  else
    vim.api.nvim_buf_set_lines(state.chat_buf, -1, -1, false, lines)
  end

  vim.api.nvim_set_option_value("modifiable", was_mod, { buf = state.chat_buf })

  if state.chat_win and vim.api.nvim_win_is_valid(state.chat_win) then
    local last_line = vim.api.nvim_buf_line_count(state.chat_buf)
    pcall(vim.api.nvim_win_set_cursor, state.chat_win, { last_line, 0 })
  end
end

local function render_session_messages()
  if not state.chat_buf or not vim.api.nvim_buf_is_valid(state.chat_buf) then
    return
  end
  vim.api.nvim_set_option_value("modifiable", true, { buf = state.chat_buf })
  vim.api.nvim_buf_set_lines(state.chat_buf, 0, -1, false, { "" })
  vim.api.nvim_set_option_value("modifiable", false, { buf = state.chat_buf })

  if type(state.session_summary) == "string" and state.session_summary ~= "" then
    local sum_block = { "", "## Session Summary", "" }
    for _, l in ipairs(vim.split(state.session_summary, "\n", { plain = true })) do
      table.insert(sum_block, l)
    end
    append_chat_lines(sum_block)
  end

  for _, m in ipairs(state.messages) do
    local header = m.role == "user" and "## You" or (m.role == "assistant" and "## Assistant" or "## System")
    local block = { "", header, "" }
    for _, l in ipairs(vim.split(m.content or "", "\n", { plain = true })) do
      table.insert(block, l)
    end
    append_chat_lines(block)
  end
end

---@param opts? table
---@return boolean, table?
function M.load_session(opts)
  opts = opts or {}
  local root = opts.workspace_root or state.workspace_root or require("chatollama.agent.policy").get_workspace_root()
  state.workspace_root = root
  state.session_loaded = true

  local memory = require("chatollama.memory")
  local session, info = memory.load(root, opts)
  if not session then
    return false, info
  end

  state.messages = session.messages or {}
  state.session_summary = type(session.summary) == "string" and session.summary or nil
  if type(session.persona) == "string" and session.persona ~= "" then
    M.set_persona(session.persona, { silent = true })
  end
  if session.mode == "agent" then
    state.mode = "agent"
  end

  render_session_messages()
  M.update_winbar()
  return true, info
end

---@param opts? table
---@return boolean, string?
function M.save_session(opts)
  opts = opts or {}
  local cfg = Config.options or {}
  if cfg.memory and cfg.memory.enabled == false and opts.force ~= true then
    return false, "memory disabled"
  end
  local root = opts.workspace_root or state.workspace_root or require("chatollama.agent.policy").get_workspace_root()
  state.workspace_root = root
  local memory = require("chatollama.memory")
  return memory.save({
    persona = state.persona_id,
    mode = state.mode,
    summary = state.session_summary,
    messages = state.messages,
  }, root, opts)
end

---@param opts? { offline?: boolean }
---@param cb? fun(res: table)
function M.compact_session(opts, cb)
  opts = opts or {}
  local memory = require("chatollama.memory")
  M.set_status("compacting")
  memory.compact(state.messages, {
    prev_summary = state.session_summary,
    offline = opts.offline,
    on_transition = function(msg)
      M.set_status(msg)
    end,
  }, function(res)
    state.session_summary = res.summary
    state.messages = res.messages or state.messages
    render_session_messages()
    M.save_session()
    M.set_status(nil)
    if cb then
      cb(res)
    end
  end)
end

---@param role "user"|"assistant"|"system"
---@param text string
function M.append_message(role, text)
  table.insert(state.messages, { role = role, content = text })
  local header = role == "user" and "## You" or (role == "assistant" and "## Assistant" or "## System")
  local block = { "", header, "" }
  for _, l in ipairs(vim.split(text or "", "\n", { plain = true })) do
    table.insert(block, l)
  end
  append_chat_lines(block)
  M.update_winbar()
end

---@param chunk string
function M.append_stream_chunk(chunk)
  if not chunk or chunk == "" then
    return
  end
  if not state.chat_buf or not vim.api.nvim_buf_is_valid(state.chat_buf) then
    return
  end

  if not state.streaming_header_written then
    state.streaming_header_written = true
    append_chat_lines({ "", "## Assistant", "", "" })
  end

  local was_mod = vim.api.nvim_get_option_value("modifiable", { buf = state.chat_buf })
  vim.api.nvim_set_option_value("modifiable", true, { buf = state.chat_buf })

  local last_idx = vim.api.nvim_buf_line_count(state.chat_buf) - 1
  local last_text = vim.api.nvim_buf_get_lines(state.chat_buf, last_idx, last_idx + 1, false)[1] or ""
  local combined = last_text .. chunk
  local replacement = vim.split(combined, "\n", { plain = true })
  vim.api.nvim_buf_set_lines(state.chat_buf, last_idx, last_idx + 1, false, replacement)

  vim.api.nvim_set_option_value("modifiable", was_mod, { buf = state.chat_buf })

  if state.chat_win and vim.api.nvim_win_is_valid(state.chat_win) then
    local new_last = vim.api.nvim_buf_line_count(state.chat_buf)
    pcall(vim.api.nvim_win_set_cursor, state.chat_win, { new_last, 0 })
  end
end

---@param name string
---@param content string
---@param kind? string
function M.append_tool_block(name, content, kind)
  local label = kind or "call"
  local lines = {
    "",
    "<!-- fold:start -->",
    string.format("> **Tool %s:** `%s`", label, name),
    "```text",
  }
  for _, l in ipairs(vim.split(content or "", "\n", { plain = true })) do
    table.insert(lines, l)
  end
  table.insert(lines, "```")
  table.insert(lines, "<!-- fold:end -->")
  append_chat_lines(lines)
end

local function ensure_buffers()
  if not state.chat_buf or not vim.api.nvim_buf_is_valid(state.chat_buf) then
    state.chat_buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_set_option_value("buftype", "nofile", { buf = state.chat_buf })
    vim.api.nvim_set_option_value("bufhidden", "hide", { buf = state.chat_buf })
    vim.api.nvim_set_option_value("swapfile", false, { buf = state.chat_buf })
    vim.api.nvim_set_option_value("filetype", "markdown", { buf = state.chat_buf })
    vim.api.nvim_set_option_value("modifiable", false, { buf = state.chat_buf })
  end

  if not state.input_buf or not vim.api.nvim_buf_is_valid(state.input_buf) then
    state.input_buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_set_option_value("buftype", "nofile", { buf = state.input_buf })
    vim.api.nvim_set_option_value("bufhidden", "hide", { buf = state.input_buf })
    vim.api.nvim_set_option_value("swapfile", false, { buf = state.input_buf })
    vim.api.nvim_set_option_value("filetype", "markdown", { buf = state.input_buf })
  end
end

local function close_windows()
  if state.input_win and vim.api.nvim_win_is_valid(state.input_win) then
    vim.api.nvim_win_close(state.input_win, true)
  end
  if state.chat_win and vim.api.nvim_win_is_valid(state.chat_win) then
    vim.api.nvim_win_close(state.chat_win, true)
  end
  state.input_win = nil
  state.chat_win = nil
end

---@param dir 1|-1
local function jump_code_block(dir)
  local chat_win = state.chat_win
  local chat_buf = state.chat_buf
  if
    not chat_win
    or not vim.api.nvim_win_is_valid(chat_win)
    or not chat_buf
    or not vim.api.nvim_buf_is_valid(chat_buf)
  then
    return
  end
  local cur = vim.api.nvim_win_get_cursor(chat_win)[1]
  local total = vim.api.nvim_buf_line_count(chat_buf)
  local line_nr = cur + dir
  while line_nr >= 1 and line_nr <= total do
    local text = vim.api.nvim_buf_get_lines(chat_buf, line_nr - 1, line_nr, false)[1] or ""
    if text:match("^```%w+") then
      vim.api.nvim_win_set_cursor(chat_win, { line_nr, 0 })
      return
    end
    line_nr = line_nr + dir
  end
end

local function yank_code_block_at_cursor()
  local chat_win = state.chat_win
  local chat_buf = state.chat_buf
  if
    not chat_win
    or not vim.api.nvim_win_is_valid(chat_win)
    or not chat_buf
    or not vim.api.nvim_buf_is_valid(chat_buf)
  then
    return
  end
  local cur = vim.api.nvim_win_get_cursor(chat_win)[1]
  local lines = vim.api.nvim_buf_get_lines(chat_buf, 0, -1, false)
  local start_fence = nil
  for i = cur, 1, -1 do
    if lines[i]:match("^```") then
      start_fence = i
      break
    end
  end
  if not start_fence then
    return
  end
  local end_fence = nil
  for i = start_fence + 1, #lines do
    if lines[i]:match("^```%s*$") then
      end_fence = i
      break
    end
  end
  if not end_fence or end_fence <= start_fence + 1 then
    return
  end
  local block = {}
  for i = start_fence + 1, end_fence - 1 do
    table.insert(block, lines[i])
  end
  vim.fn.setreg("+", table.concat(block, "\n"))
  vim.notify("Code block copied to '+' register", vim.log.levels.INFO)
end

local function bind_keymaps()
  local chat_buf = assert(state.chat_buf, "chat_buf not initialized")
  local input_buf = assert(state.input_buf, "input_buf not initialized")

  for _, buf in ipairs({ chat_buf, input_buf }) do
    local opts = { buffer = buf, silent = true, nowait = true }
    vim.keymap.set("n", "q", function()
      M.close()
    end, vim.tbl_extend("force", opts, { desc = "Close ChatOllama sidebar" }))
    vim.keymap.set("n", "gl", function()
      M.toggle_layout()
    end, vim.tbl_extend("force", opts, { desc = "Toggle sidebar/float layout" }))
    vim.keymap.set({ "n", "i" }, "<C-c>", function()
      M.stop()
    end, vim.tbl_extend("force", opts, { desc = "Stop active generation" }))
    vim.keymap.set("n", "gc", function()
      M.clear()
    end, vim.tbl_extend("force", opts, { desc = "Clear conversation" }))
  end

  local chat_opts = { buffer = chat_buf, silent = true, nowait = true }
  vim.keymap.set("n", "]c", function()
    jump_code_block(1)
  end, vim.tbl_extend("force", chat_opts, { desc = "Next code block" }))
  vim.keymap.set("n", "[c", function()
    jump_code_block(-1)
  end, vim.tbl_extend("force", chat_opts, { desc = "Previous code block" }))
  vim.keymap.set("n", "y", yank_code_block_at_cursor, vim.tbl_extend("force", chat_opts, { desc = "Yank code block" }))

  local input_opts = { buffer = input_buf, silent = true, nowait = true }
  local function submit_from_input()
    local lines = vim.api.nvim_buf_get_lines(input_buf, 0, -1, false)
    local text = vim.trim(table.concat(lines, "\n"))
    vim.api.nvim_buf_set_lines(input_buf, 0, -1, false, { "" })
    if text ~= "" then
      M.send(text)
    end
  end

  vim.keymap.set(
    { "n", "i" },
    "<C-s>",
    submit_from_input,
    vim.tbl_extend("force", input_opts, { desc = "Send message" })
  )
  vim.keymap.set("n", "<CR>", submit_from_input, vim.tbl_extend("force", input_opts, { desc = "Send message" }))
  vim.keymap.set(
    "i",
    "<C-Space>",
    "<C-x><C-o>",
    vim.tbl_extend("force", input_opts, { desc = "Complete @refs/commands" })
  )
  vim.api.nvim_set_option_value("omnifunc", "v:lua.require'chatollama.ui.sidebar'.omnifunc", { buf = input_buf })

  vim.keymap.set("i", "<C-p>", function()
    if #state.history == 0 then
      return
    end
    state.history_idx = math.max(1, (state.history_idx == 0 and #state.history or state.history_idx - 1))
    local item = state.history[state.history_idx]
    if item then
      vim.api.nvim_buf_set_lines(input_buf, 0, -1, false, vim.split(item, "\n", { plain = true }))
    end
  end, vim.tbl_extend("force", input_opts, { desc = "Previous input history" }))

  vim.keymap.set("i", "<C-n>", function()
    if #state.history == 0 then
      return
    end
    if state.history_idx >= #state.history then
      state.history_idx = 0
      vim.api.nvim_buf_set_lines(input_buf, 0, -1, false, { "" })
      return
    end
    state.history_idx = state.history_idx + 1
    local item = state.history[state.history_idx]
    if item then
      vim.api.nvim_buf_set_lines(input_buf, 0, -1, false, vim.split(item, "\n", { plain = true }))
    end
  end, vim.tbl_extend("force", input_opts, { desc = "Next input history" }))

  local group = vim.api.nvim_create_augroup(INPUT_AUGROUP, { clear = true })
  vim.api.nvim_create_autocmd({ "TextChanged", "TextChangedI" }, {
    group = group,
    buffer = input_buf,
    callback = function()
      if state.input_win and vim.api.nvim_win_is_valid(state.input_win) then
        local count = vim.api.nvim_buf_line_count(input_buf)
        local target_h = math.min(8, math.max(3, count))
        pcall(vim.api.nvim_win_set_height, state.input_win, target_h)
      end
    end,
  })
end

local function configure_windows()
  local chat_win = assert(state.chat_win, "chat_win not initialized")
  local input_win = assert(state.input_win, "input_win not initialized")

  vim.api.nvim_set_option_value("wrap", true, { win = chat_win })
  vim.api.nvim_set_option_value("linebreak", true, { win = chat_win })
  vim.api.nvim_set_option_value("foldmethod", "marker", { win = chat_win })
  vim.api.nvim_set_option_value("foldmarker", "<!-- fold:start -->,<!-- fold:end -->", { win = chat_win })
  vim.api.nvim_set_option_value("foldlevel", 0, { win = chat_win })
  vim.api.nvim_set_option_value("number", false, { win = chat_win })
  vim.api.nvim_set_option_value("relativenumber", false, { win = chat_win })

  vim.api.nvim_set_option_value("wrap", true, { win = input_win })
  vim.api.nvim_set_option_value("number", false, { win = input_win })
  vim.api.nvim_set_option_value("relativenumber", false, { win = input_win })
end

---@param opts? { layout?: "sidebar"|"float", mode?: "chat"|"agent" }
---@return table
function M.open(opts)
  opts = opts or {}
  local ui_cfg = (Config.options and Config.options.ui) or {}
  state.layout = opts.layout or state.layout or ui_cfg.layout or "sidebar"
  state.mode = opts.mode or state.mode or "chat"

  local cur_buf = vim.api.nvim_get_current_buf()
  ensure_buffers()
  if cur_buf ~= state.chat_buf and cur_buf ~= state.input_buf and vim.api.nvim_buf_is_valid(cur_buf) then
    state.source_buf = cur_buf
  end
  local chat_buf = assert(state.chat_buf, "chat_buf not initialized")
  local input_buf = assert(state.input_buf, "input_buf not initialized")

  local cfg = Config.options or {}
  local cur_root = require("chatollama.agent.policy").get_workspace_root()
  if cfg.memory and cfg.memory.enabled ~= false then
    if not state.session_loaded or state.workspace_root ~= cur_root then
      local loaded, info = M.load_session({ workspace_root = cur_root })
      if loaded and info and info.source == "pm_agent" and (info.imported or 0) > 0 then
        M.save_session({ workspace_root = cur_root })
      end
    end
  else
    state.workspace_root = cur_root
  end

  if M.is_open() and state.input_win then
    vim.api.nvim_set_current_win(state.input_win)
    M.update_winbar()
    return state
  end

  close_windows()

  if state.layout == "float" then
    local total_w = math.max(40, math.floor(vim.o.columns * 0.8))
    local total_h = math.max(12, math.floor(vim.o.lines * 0.8))
    local row = math.floor((vim.o.lines - total_h) / 2)
    local col = math.floor((vim.o.columns - total_w) / 2)
    local input_h = 3
    local chat_h = math.max(6, total_h - input_h - 2)

    state.chat_win = vim.api.nvim_open_win(chat_buf, true, {
      relative = "editor",
      row = row,
      col = col,
      width = total_w,
      height = chat_h,
      border = "rounded",
      title = " ChatOllama ",
      title_pos = "center",
    })

    state.input_win = vim.api.nvim_open_win(input_buf, true, {
      relative = "editor",
      row = row + chat_h + 2,
      col = col,
      width = total_w,
      height = input_h,
      border = "rounded",
      title = " Prompt (<C-s> send) ",
      title_pos = "center",
    })
  else
    local width_ratio = tonumber(ui_cfg.width) or 0.42
    local width = math.max(32, math.floor(vim.o.columns * width_ratio))
    vim.cmd("botright vsplit")
    local chat_win = vim.api.nvim_get_current_win()
    state.chat_win = chat_win
    vim.api.nvim_win_set_buf(chat_win, chat_buf)
    vim.api.nvim_win_set_width(chat_win, width)

    vim.cmd("belowright 3split")
    local input_win = vim.api.nvim_get_current_win()
    state.input_win = input_win
    vim.api.nvim_win_set_buf(input_win, input_buf)
  end

  configure_windows()
  bind_keymaps()
  M.update_winbar()
  return state
end

function M.close()
  close_windows()
end

---@param opts? { layout?: "sidebar"|"float", mode?: "chat"|"agent" }
---@return boolean
function M.toggle(opts)
  if M.is_open() then
    M.close()
    return false
  end
  M.open(opts)
  return true
end

---@return "sidebar"|"float"
function M.toggle_layout()
  state.layout = state.layout == "sidebar" and "float" or "sidebar"
  if M.is_open() then
    close_windows()
    M.open({ layout = state.layout, mode = state.mode })
  end
  return state.layout
end

function M.clear(opts)
  opts = opts or {}
  state.messages = {}
  state.session_summary = nil
  state.persona_id = nil
  state.persona_prompt = nil
  state.session_loaded = false
  state.last_ctx_used = nil
  state.streaming_header_written = false
  if state.chat_buf and vim.api.nvim_buf_is_valid(state.chat_buf) then
    vim.api.nvim_set_option_value("modifiable", true, { buf = state.chat_buf })
    vim.api.nvim_buf_set_lines(state.chat_buf, 0, -1, false, { "" })
    vim.api.nvim_set_option_value("modifiable", false, { buf = state.chat_buf })
  end
  local cfg = Config.options or {}
  if cfg.memory and cfg.memory.enabled ~= false and opts.persist ~= false then
    require("chatollama.memory").clear(state.workspace_root)
  end
  M.set_status(nil)
end

function M.stop()
  if state.active_stream then
    state.active_stream.cancel()
    state.active_stream = nil
  end
  state.streaming_header_written = false
  M.set_status("stopped")
end

---@param text string
---@param opts? { role?: "chat"|"agent"|"edit", system_prompt?: string, bufnr?: integer, tools?: string[], temperature?: number, max_output_tokens?: integer }
function M.send(text, opts)
  opts = opts or {}
  if not text or vim.trim(text) == "" then
    return
  end

  if text == "/clear" then
    M.clear()
    return
  end
  if text == "/stop" then
    M.stop()
    return
  end
  if text == "/basket" then
    require("chatollama.commands").dispatch({ fargs = { "basket", "open" } })
    return
  end
  if text == "/compact" then
    M.compact_session()
    return
  end
  if text == "/save" then
    local ok_save, spath = M.save_session({ force = true })
    if ok_save then
      M.append_message("system", "Session saved: " .. tostring(spath))
    else
      M.append_message("system", "Session save failed: " .. tostring(spath))
    end
    return
  end
  if vim.trim(text) == "/persona" then
    require("chatollama.commands").dispatch({ fargs = { "persona" } })
    return
  end
  local persona_arg = text:match("^/persona%s+(.+)$")
  if persona_arg then
    local ok_p, res_p = M.set_persona(vim.trim(persona_arg))
    if not ok_p then
      M.append_message("system", "Persona error: " .. tostring(res_p))
    end
    return
  end
  if text == "/agent" then
    state.mode = "agent"
    M.update_winbar({ status = "agent" })
    return
  end
  if text == "/chat" then
    state.mode = "chat"
    M.update_winbar({ status = "chat" })
    return
  end
  if vim.trim(text) == "/preset" then
    require("chatollama.commands").dispatch({ fargs = { "preset" } })
    return
  end
  local preset_arg = text:match("^/preset%s+(.+)$")
  if preset_arg then
    local resolved, err = Config.set_preset(vim.trim(preset_arg))
    if resolved then
      M.update_winbar()
    else
      M.append_message("system", "Preset error: " .. tostring(err))
    end
    return
  end

  if not M.is_open() then
    M.open({ mode = opts.role == "agent" and "agent" or state.mode })
  end

  table.insert(state.history, text)
  state.history_idx = 0

  if opts.system_prompt and #state.messages == 0 then
    table.insert(state.messages, { role = "system", content = opts.system_prompt })
  end

  M.append_message("user", text)
  state.streaming_header_written = false
  M.set_status("streaming")

  local role = opts.role or (state.mode == "agent" and "agent" or "chat")
  local cfg = Config.options or {}
  local inf = cfg.inference or {}

  if role == "agent" then
    local prior_history = {}
    for i = 1, #state.messages - 1 do
      local m = state.messages[i]
      table.insert(prior_history, { role = m.role, content = m.content })
    end

    local agent = require("chatollama.agent")
    local streamed_any = false
    local current_step_status = "streaming"
    state.active_stream = agent.run({
      prompt = text,
      history = prior_history,
      system_prompt = build_effective_system(opts.system_prompt),
      bufnr = opts.bufnr or state.source_buf,
      tools = opts.tools,
      temperature = opts.temperature,
      max_output_tokens = opts.max_output_tokens,
    }, {
      on_transition = function(msg)
        M.set_status(msg)
      end,
      on_step = function(step, max_steps, stats)
        if stats and stats.total_tokens then
          state.last_ctx_used = stats.total_tokens
        end
        current_step_status = string.format("agent step %d/%d", step, max_steps)
        M.set_status(current_step_status)
      end,
      on_chunk = function(c)
        if c and c.content and c.content ~= "" then
          if state.status ~= current_step_status then
            M.set_status(current_step_status)
          end
          streamed_any = true
          M.append_stream_chunk(c.content)
        end
      end,
      on_tool_call = function(tc)
        local ok_enc, args_str = pcall(vim.json.encode, tc.arguments or {})
        M.append_tool_block(tc.name, ok_enc and args_str or "{}", "call")
        M.set_status("tool:" .. tostring(tc.name))
      end,
      on_tool_result = function(tc, res)
        local body = res.ok and (res.content or "ok") or ("ERROR: " .. tostring(res.error or "failed"))
        M.append_tool_block(tc.name, body, "output")
        state.streaming_header_written = false
      end,
      on_done = function(res)
        state.active_stream = nil
        state.streaming_header_written = false
        local final_text = res.content or ""
        if res.reason and res.reason ~= "completed" then
          if streamed_any then
            if final_text ~= "" then
              table.insert(state.messages, { role = "assistant", content = final_text })
            end
            M.append_message("system", string.format("Agent stopped (%s).", res.reason))
          elseif final_text ~= "" then
            M.append_message("system", final_text)
          end
        elseif final_text ~= "" then
          table.insert(state.messages, { role = "assistant", content = final_text })
        end
        if res.metrics and (res.metrics.prompt_eval_count or 0) > 0 then
          state.last_ctx_used = (res.metrics.prompt_eval_count or 0) + (res.metrics.eval_count or 0)
        end
        state.last_metrics = res.metrics
        state.status = nil
        M.save_session()
        M.update_winbar({
          ctx_used = state.last_ctx_used,
          tokens_per_second = res.metrics and res.metrics.tokens_per_second,
          status = "",
        })
      end,
      on_error = function(err)
        state.active_stream = nil
        state.streaming_header_written = false
        M.append_message("system", "Error: " .. tostring(err))
        M.set_status("error")
      end,
    })
    return
  end

  local context = require("chatollama.context")
  local budget = require("chatollama.context.budget")
  local system_msg = nil
  local history_msgs = {}
  for _, msg in ipairs(state.messages) do
    if msg.role == "system" and not system_msg then
      system_msg = msg.content
    else
      table.insert(history_msgs, { role = msg.role, content = msg.content })
    end
  end

  local chat_cancelled = false
  local inner_chat_handle = nil
  state.active_stream = {
    cancel = function()
      chat_cancelled = true
      if inner_chat_handle and inner_chat_handle.cancel then
        inner_chat_handle.cancel()
      end
    end,
    is_active = function()
      if chat_cancelled then
        return false
      end
      if inner_chat_handle and inner_chat_handle.is_active then
        return inner_chat_handle.is_active()
      end
      return true
    end,
  }

  inner_chat_handle = context.build_context_blocks_async(text, {
    bufnr = opts.bufnr or state.source_buf,
    on_transition = function(msg)
      M.set_status(msg)
    end,
  }, function(ctx_blocks)
    if chat_cancelled then
      return
    end
    local packed = budget.pack({
      num_ctx = inf.num_ctx or 4096,
      max_output_tokens = opts.max_output_tokens or inf.max_output_tokens or 768,
      system = build_effective_system(system_msg),
      context_blocks = ctx_blocks,
      history = history_msgs,
    })
    state.last_ctx_used = packed.stats.total_tokens
    M.update_winbar()

    inner_chat_handle = providers.chat_stream(role, {
      messages = packed.messages,
      temperature = opts.temperature,
      max_output_tokens = opts.max_output_tokens,
    }, {
      on_transition = function(msg)
        M.set_status(msg)
      end,
      on_chunk = function(c)
        if c and c.content and c.content ~= "" then
          if state.status ~= "streaming" then
            M.set_status("streaming")
          end
          M.append_stream_chunk(c.content)
        end
      end,
      on_done = function(res)
        state.active_stream = nil
        state.streaming_header_written = false
        table.insert(state.messages, { role = "assistant", content = res.content or "" })
        if res.metrics and (res.metrics.prompt_eval_count or 0) > 0 then
          state.last_ctx_used = (res.metrics.prompt_eval_count or 0) + (res.metrics.eval_count or 0)
        end
        state.last_metrics = res.metrics
        state.status = nil
        M.save_session()
        M.update_winbar({
          ctx_used = state.last_ctx_used,
          tokens_per_second = res.metrics and res.metrics.tokens_per_second,
          status = "",
        })
      end,
      on_error = function(err)
        state.active_stream = nil
        state.streaming_header_written = false
        M.append_message("system", "Error: " .. tostring(err))
        M.set_status("error")
      end,
    })
  end)
end

return M

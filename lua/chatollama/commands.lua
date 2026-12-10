local Config = require("chatollama.config")
local presets = require("chatollama.presets")
local prompts = require("chatollama.prompts")
local providers = require("chatollama.providers")
local ollama = require("chatollama.providers.ollama")
local diff = require("chatollama.ui.diff")
local picker = require("chatollama.ui.picker")
local sidebar = require("chatollama.ui.sidebar")

local M = {}

local SUBCOMMANDS = {
  "chat",
  "agent",
  "edit",
  "run",
  "prompt",
  "preset",
  "models",
  "status",
  "stop",
  "basket",
  "pm",
  "persona",
  "session",
  "rag",
}
local PROMPT_SUBCOMMANDS = { "list", "new", "edit", "clone", "reset", "delete" }
local BASKET_SUBCOMMANDS = { "open", "add", "remove", "clear", "review", "import" }
local PM_SUBCOMMANDS = { "chat", "review", "basket", "action", "project" }
local PM_ACTIONS = {
  "pm_code_review",
  "pm_architecture",
  "pm_task_breakdown",
  "pm_tdd_planning",
  "pm_tech_debt",
}
local SESSION_SUBCOMMANDS = { "status", "load", "save", "clear", "compact", "import", "export" }
local RAG_SUBCOMMANDS = { "index", "status", "clear" }

local function ensure_setup()
  if vim.tbl_isempty(Config.options) then
    require("chatollama").setup()
  end
end

---@param text string
---@return string
local function strip_markdown_fences(text)
  local trimmed = vim.trim(text or "")
  local inner = trimmed:match("^```[%w_-]*\n(.*)\n```$")
  if inner then
    return inner
  end
  local inner_no_lang = trimmed:match("^```\n(.*)\n```$")
  if inner_no_lang then
    return inner_no_lang
  end
  return text
end

---@param bufnr integer
---@param opts table
---@return integer, integer, string[]
local function get_target_range(bufnr, opts)
  local line_count = vim.api.nvim_buf_line_count(bufnr)
  local start_line = 1
  local end_line = line_count
  if opts and opts.range and opts.range > 0 and opts.line1 and opts.line2 then
    start_line = math.max(1, opts.line1)
    end_line = math.min(line_count, opts.line2)
  end
  local lines = vim.api.nvim_buf_get_lines(bufnr, start_line - 1, end_line, false)
  return start_line, end_line, lines
end

---@param bufnr integer
---@return string, string
local function collect_diagnostics_text(bufnr)
  local diags = vim.diagnostic.get(bufnr)
  if #diags == 0 then
    return "No diagnostics", "No diagnostics"
  end
  local lines = {}
  for _, d in ipairs(diags) do
    table.insert(lines, string.format("Line %d: %s", (d.lnum or 0) + 1, d.message or ""))
  end
  return lines[1], table.concat(lines, "\n")
end

---@param bufnr integer
---@param start_line integer
---@param end_line integer
---@param old_lines string[]
---@param instruction string
local function run_edit_request(bufnr, start_line, end_line, old_lines, instruction)
  local filetype = vim.api.nvim_get_option_value("filetype", { buf = bufnr })
  local prompt = string.format(
    "Edit the following %s code according to the instruction. Return ONLY the modified code without markdown fences or explanations.\n\nInstruction: %s\n\nCode:\n%s",
    filetype,
    instruction,
    table.concat(old_lines, "\n")
  )

  vim.notify("ChatOllama: generating edit...", vim.log.levels.INFO)
  providers.chat_stream("edit", {
    messages = { { role = "user", content = prompt } },
  }, {
    on_done = function(res)
      local cleaned = strip_markdown_fences(res.content or "")
      local new_lines = vim.split(cleaned, "\n", { plain = true })
      diff.open({
        bufnr = bufnr,
        start_line = start_line,
        end_line = end_line,
        old_lines = old_lines,
        new_lines = new_lines,
        on_refine = function(next_instruction)
          run_edit_request(bufnr, start_line, end_line, old_lines, next_instruction)
        end,
      })
    end,
    on_error = function(err)
      vim.notify("ChatOllama edit error: " .. tostring(err), vim.log.levels.ERROR)
    end,
  })
end

---@param template_id string
---@param args string[]
---@param opts table
local function execute_template(template_id, args, opts)
  local bufnr = vim.api.nvim_get_current_buf()
  local start_line, end_line, old_lines = get_target_range(bufnr, opts)
  local filetype = vim.api.nvim_get_option_value("filetype", { buf = bufnr })
  local first_diag, all_diags = collect_diagnostics_text(bufnr)
  local tpl_pre = prompts.get(template_id)

  local input_lines = old_lines
  if tpl_pre and tpl_pre.meta and tpl_pre.meta.strategy == "quick_fix" then
    input_lines = {}
    for i, line in ipairs(old_lines) do
      table.insert(input_lines, string.format("%d %s", start_line + i - 1, line))
    end
  end
  local input_text = table.concat(input_lines, "\n")

  local user_input_override = nil
  if #args > 0 and tpl_pre and tpl_pre.meta and type(tpl_pre.meta.variables) == "table" then
    for _, v in ipairs(tpl_pre.meta.variables) do
      if type(v) == "table" and v.name == "input" and v.source == "user_input" then
        user_input_override = table.concat(args, " ")
        break
      end
    end
  end

  local vars = {
    input = user_input_override or input_text,
    selection = input_text,
    filetype = filetype,
    file = vim.api.nvim_buf_get_name(bufnr),
    diagnostic = first_diag,
    diagnostics = all_diags,
    lang = args[1],
  }

  local rendered, tpl_or_err = prompts.render(template_id, vars)
  if not rendered or type(tpl_or_err) ~= "table" then
    vim.notify("ChatOllama run: " .. tostring(tpl_or_err), vim.log.levels.ERROR)
    return
  end

  local tpl = tpl_or_err
  local strategy = tpl.meta.strategy or "display"
  local role = tpl.meta.model_role or (tpl.meta.mode == "edit" and "edit" or "chat")

  if strategy == "diff_inline" or strategy == "replace" or strategy == "append" or strategy == "prepend" then
    providers.chat_stream(role, {
      messages = { { role = "user", content = rendered } },
      temperature = tpl.meta.params and tpl.meta.params.temperature,
      max_output_tokens = tpl.meta.params and tpl.meta.params.max_output_tokens,
    }, {
      on_done = function(res)
        local cleaned = strip_markdown_fences(res.content or "")
        local generated = vim.split(cleaned, "\n", { plain = true })
        local new_lines = generated

        if strategy == "append" then
          new_lines = vim.list_extend(vim.deepcopy(old_lines), generated)
        elseif strategy == "prepend" then
          new_lines = vim.list_extend(vim.deepcopy(generated), old_lines)
        end

        diff.open({
          bufnr = bufnr,
          start_line = start_line,
          end_line = end_line,
          old_lines = old_lines,
          new_lines = new_lines,
        })
      end,
      on_error = function(err)
        vim.notify("ChatOllama run error: " .. tostring(err), vim.log.levels.ERROR)
      end,
    })
    return
  elseif strategy == "quick_fix" then
    providers.chat_stream(role, {
      messages = { { role = "user", content = rendered } },
      temperature = tpl.meta.params and tpl.meta.params.temperature,
      max_output_tokens = tpl.meta.params and tpl.meta.params.max_output_tokens,
    }, {
      on_done = function(res)
        local content = vim.trim(res.content or "")
        if content == "" or content == "<OK>" then
          vim.fn.setqflist({}, "r")
          vim.notify("ChatOllama: no readability issues found (<OK>)", vim.log.levels.INFO)
          return
        end

        local qf_items = {}
        for _, line in ipairs(vim.split(content, "\n", { plain = true })) do
          local lnum_str, msg = line:match("^%s*(%d+)%s*[|:]%s*(.+)$")
          local lnum = tonumber(lnum_str)
          if lnum and msg and vim.trim(msg) ~= "" then
            table.insert(qf_items, {
              bufnr = bufnr,
              lnum = lnum,
              col = 1,
              text = vim.trim(msg),
            })
          end
        end

        vim.fn.setqflist(qf_items, "r")
        if #qf_items > 0 then
          pcall(vim.cmd, "copen")
          vim.notify(string.format("ChatOllama: %d issue(s) added to quickfix", #qf_items), vim.log.levels.INFO)
        else
          vim.notify("ChatOllama: no quickfix items parsed from response", vim.log.levels.INFO)
        end
      end,
      on_error = function(err)
        vim.notify("ChatOllama run error: " .. tostring(err), vim.log.levels.ERROR)
      end,
    })
    return
  end

  sidebar.open({ mode = tpl.meta.mode == "agent" and "agent" or "chat" })
  sidebar.send(rendered, {
    role = role,
    tools = tpl.meta.tools,
    temperature = tpl.meta.params and tpl.meta.params.temperature,
    max_output_tokens = tpl.meta.params and tpl.meta.params.max_output_tokens,
  })
end

---@param extra_prompt? string
local function start_basket_review(extra_prompt)
  local basket = require("chatollama.context.basket")
  if basket.count() == 0 then
    vim.notify("ChatOllama basket is empty. Use :ChatOllama basket add first.", vim.log.levels.WARN)
    return
  end
  local function dispatch_review(instruction)
    local suffix = (instruction and vim.trim(instruction) ~= "") and vim.trim(instruction)
      or "Review the integration, architecture, and potential issues across these files."
    sidebar.open({ mode = sidebar.get_state().mode })
    sidebar.send("@basket\n\n" .. suffix)
  end
  if extra_prompt and vim.trim(extra_prompt) ~= "" then
    dispatch_review(extra_prompt)
  else
    picker.input({ prompt = "Basket review focus: " }, function(input_instr)
      if input_instr and vim.trim(input_instr) ~= "" then
        dispatch_review(input_instr)
      end
    end)
  end
end

---@param action string
---@param args string[]
local function handle_basket(action, args)
  local basket = require("chatollama.context.basket")
  local ui_basket = require("chatollama.ui.basket")
  local sub = (action and action ~= "") and action or "open"

  if sub == "add" then
    local target = args[1]
    local ok, res
    if target and target ~= "" then
      ok, res = basket.add(target)
    else
      ok, res = basket.add_current_buffer()
    end
    if ok and type(res) == "table" then
      sidebar.update_winbar({ basket_count = basket.count() })
      vim.notify("Added to basket: " .. tostring(res.rel_path), vim.log.levels.INFO)
    else
      vim.notify("ChatOllama basket: " .. tostring(res), vim.log.levels.WARN)
    end
  elseif sub == "remove" then
    local target = args[1]
    if target and target ~= "" then
      local removed = basket.remove(target)
      sidebar.update_winbar({ basket_count = basket.count() })
      vim.notify(
        removed and ("Removed from basket: " .. target) or ("Not in basket: " .. target),
        removed and vim.log.levels.INFO or vim.log.levels.WARN
      )
    else
      local items = basket.list()
      if #items == 0 then
        vim.notify("ChatOllama basket is empty", vim.log.levels.INFO)
        return
      end
      picker.select(items, {
        prompt = "Remove file from basket:",
        format_item = function(item)
          return string.format("%s (%d lines, %s)", item.rel_path, item.stats.lines, item.stats.size_str)
        end,
      }, function(choice)
        if choice then
          basket.remove(choice.path)
          sidebar.update_winbar({ basket_count = basket.count() })
          vim.notify("Removed from basket: " .. choice.rel_path, vim.log.levels.INFO)
        end
      end)
    end
  elseif sub == "clear" then
    basket.clear()
    sidebar.update_winbar({ basket_count = 0 })
    vim.notify("ChatOllama basket cleared", vim.log.levels.INFO)
  elseif sub == "review" then
    start_basket_review(table.concat(args, " "))
  elseif sub == "import" then
    local ok, count_or_err = require("chatollama.integrations.pm_agent").import_basket()
    if ok then
      sidebar.update_winbar({ basket_count = basket.count() })
      vim.notify(
        string.format("Imported %d file(s) from pm-agent.nvim basket", tonumber(count_or_err) or 0),
        vim.log.levels.INFO
      )
    else
      vim.notify("ChatOllama basket import: " .. tostring(count_or_err), vim.log.levels.WARN)
    end
  elseif sub == "open" then
    ui_basket.open({
      source_buf = vim.api.nvim_get_current_buf(),
      on_confirm = function(files)
        sidebar.update_winbar({ basket_count = #files })
        if #files > 0 then
          start_basket_review(table.concat(args, " "))
        end
      end,
    })
  else
    vim.notify("Unknown basket subcommand: " .. tostring(sub), vim.log.levels.WARN)
  end
end

---@return table[]
local function collect_all_personas()
  local items = prompts.list({ category = "persona" })
  local seen = {}
  local out = {}
  for _, tpl in ipairs(items) do
    seen[tpl.id] = true
    table.insert(out, {
      id = tpl.id,
      title = tpl.meta.title or tpl.id,
      source = tpl.source_layer,
      mode = tpl.meta.mode or "chat",
    })
  end
  for _, ext_p in ipairs(require("chatollama.extensions").list_personas()) do
    if not seen[ext_p.id] then
      table.insert(out, {
        id = ext_p.id,
        title = ext_p.title or ext_p.id,
        source = "extension:" .. tostring(ext_p.ext),
        mode = ext_p.mode or "chat",
      })
    end
  end
  table.sort(out, function(a, b)
    return a.id < b.id
  end)
  return out
end

---@param action string
local function handle_persona(action)
  if action == "clear" or action == "off" or action == "none" then
    sidebar.set_persona(nil)
    vim.notify("ChatOllama persona cleared", vim.log.levels.INFO)
    return
  end

  if action and action ~= "" and action ~= "list" then
    local ok, err = sidebar.set_persona(action)
    if ok then
      vim.notify("ChatOllama persona set to: " .. action, vim.log.levels.INFO)
    else
      vim.notify("ChatOllama persona: " .. tostring(err), vim.log.levels.WARN)
    end
    return
  end

  local personas = collect_all_personas()
  if #personas == 0 then
    vim.notify("No persona templates found", vim.log.levels.INFO)
    return
  end
  table.insert(personas, 1, { id = "clear", title = "Clear active persona", source = "builtin", mode = "chat" })

  picker.select(personas, {
    prompt = "Select active persona:",
    format_item = function(p)
      if p.id == "clear" then
        return "[clear] Disable active persona"
      end
      return string.format("[%s] %s — %s (%s)", p.source, p.id, p.title, p.mode)
    end,
  }, function(choice)
    if not choice then
      return
    end
    if choice.id == "clear" then
      sidebar.set_persona(nil)
      vim.notify("ChatOllama persona cleared", vim.log.levels.INFO)
    else
      sidebar.set_persona(choice.id)
      vim.notify("ChatOllama persona set to: " .. choice.id, vim.log.levels.INFO)
    end
  end)
end

---@param action string
---@param args string[]
---@param opts table
local function handle_pm(action, args, opts)
  local sub = (action and action ~= "") and action or "chat"
  local extra = table.concat(args, " ")

  if sub == "chat" then
    sidebar.open({ mode = "chat" })
    sidebar.set_persona("pm_tech_lead", { silent = true })
    if extra ~= "" then
      sidebar.send(extra, { role = "chat" })
    end
  elseif sub == "review" then
    local bufnr = vim.api.nvim_get_current_buf()
    sidebar.open({ mode = "chat" })
    sidebar.set_persona("pm_tech_lead", { silent = true })
    local function send_review(focus_text)
      local req = (focus_text and vim.trim(focus_text) ~= "") and vim.trim(focus_text)
        or "Review this file for architecture, Clean Code, edge cases, and tests."
      sidebar.send("@buffer\n\n" .. req, { role = "chat", bufnr = bufnr })
    end
    if extra ~= "" then
      send_review(extra)
    else
      picker.input({ prompt = "PM Review focus (empty for general review): " }, function(input_text)
        if input_text ~= nil then
          send_review(input_text)
        end
      end)
    end
  elseif sub == "basket" then
    local basket = require("chatollama.context.basket")
    if basket.count() == 0 then
      vim.notify("ChatOllama basket is empty. Use :ChatOllama basket add first.", vim.log.levels.WARN)
      return
    end
    require("chatollama.ui.basket").open({
      source_buf = vim.api.nvim_get_current_buf(),
      on_confirm = function(files)
        sidebar.update_winbar({ basket_count = #files })
        if #files > 0 then
          sidebar.open({ mode = "chat" })
          sidebar.set_persona("pm_tech_lead", { silent = true })
          start_basket_review(extra)
        end
      end,
    })
  elseif sub == "action" then
    local requested_id = args[1]
    local req_args = vim.list_slice(args, 2)
    local function run_pm_template(tid, targs)
      if #targs > 0 then
        execute_template(tid, targs, opts)
      else
        picker.input({ prompt = string.format("Requirement for %s: ", tid) }, function(input_text)
          if input_text and vim.trim(input_text) ~= "" then
            execute_template(tid, { vim.trim(input_text) }, opts)
          end
        end)
      end
    end

    if requested_id and requested_id ~= "" and prompts.get(requested_id) then
      run_pm_template(requested_id, req_args)
      return
    end

    local items = {}
    for _, id in ipairs(PM_ACTIONS) do
      local tpl = prompts.get(id)
      if tpl then
        table.insert(items, tpl)
      end
    end
    picker.select(items, {
      prompt = "Select PM / Tech Lead action:",
      format_item = function(tpl)
        return string.format("%s — %s", tpl.meta.title or tpl.id, tpl.meta.description or "")
      end,
    }, function(choice)
      if choice then
        run_pm_template(choice.id, args)
      end
    end)
  elseif sub == "project" then
    local rag = require("chatollama.context.rag")
    sidebar.open({ mode = "chat" })
    sidebar.set_persona("pm_tech_lead", { silent = true })
    sidebar.set_status("indexing")
    rag.index_project({
      on_transition = function(msg)
        sidebar.set_status(msg)
      end,
      on_progress = function(done, total)
        sidebar.set_status(string.format("indexing %d/%d", done, total))
      end,
    }, function(res)
      if res.ok then
        sidebar.set_status(nil)
        vim.notify(
          string.format("ChatOllama RAG indexed %d file(s), %d chunk(s)", res.indexed_files or 0, res.total_chunks or 0),
          vim.log.levels.INFO
        )
      elseif res.fallback then
        sidebar.set_status(nil)
        vim.notify("ChatOllama PM Project: " .. tostring(res.error), vim.log.levels.INFO)
      else
        sidebar.set_status("error")
        vim.notify("ChatOllama PM Project error: " .. tostring(res.error), vim.log.levels.WARN)
      end

      if extra ~= "" then
        sidebar.send("@search:" .. extra, { role = "chat" })
      end
    end)
  else
    vim.notify("Unknown pm subcommand: " .. tostring(sub), vim.log.levels.WARN)
  end
end

---@param action string
---@param args string[]
local function handle_session(action, args)
  local memory = require("chatollama.memory")
  local sub = (action and action ~= "") and action or "status"

  if sub == "status" then
    local st = sidebar.get_state()
    local spath = memory.session_path(st.workspace_root)
    local exists = vim.fn.filereadable(spath) == 1
    vim.notify(
      string.format(
        "ChatOllama session | messages=%d | persona=%s | saved=%s | path=%s",
        #(st.messages or {}),
        tostring(st.persona_id or "none"),
        tostring(exists),
        spath
      ),
      vim.log.levels.INFO
    )
  elseif sub == "load" then
    local ok, info = sidebar.load_session()
    if ok then
      vim.notify(
        string.format(
          "Loaded session (%s): %d message(s)",
          tostring(info and info.source),
          #(sidebar.get_state().messages or {})
        ),
        vim.log.levels.INFO
      )
    else
      vim.notify("No saved session found for current workspace", vim.log.levels.INFO)
    end
  elseif sub == "save" then
    local ok, spath = sidebar.save_session({ force = true })
    if ok then
      vim.notify("Session saved to " .. tostring(spath), vim.log.levels.INFO)
    else
      vim.notify("Session save error: " .. tostring(spath), vim.log.levels.ERROR)
    end
  elseif sub == "clear" then
    sidebar.clear()
    vim.notify("ChatOllama session cleared", vim.log.levels.INFO)
  elseif sub == "compact" then
    sidebar.compact_session({}, function(res)
      vim.notify(string.format("Session compacted (%s)", tostring(res.mode)), vim.log.levels.INFO)
    end)
  elseif sub == "import" then
    local ok, count_or_err = memory.import_pm_agent()
    if ok then
      sidebar.load_session()
      vim.notify(
        string.format("Imported %d message(s) from .pm-agent-history.json", tonumber(count_or_err) or 0),
        vim.log.levels.INFO
      )
    else
      vim.notify("ChatOllama session import: " .. tostring(count_or_err), vim.log.levels.WARN)
    end
  elseif sub == "export" then
    local st = sidebar.get_state()
    local dest = args[1]
    local md, err = memory.export_markdown({
      workspace = st.workspace_root,
      persona = st.persona_id,
      mode = st.mode,
      summary = st.session_summary,
      messages = st.messages,
    }, dest)
    if err then
      vim.notify("Session export error: " .. tostring(err), vim.log.levels.ERROR)
    elseif dest and dest ~= "" then
      vim.notify("Session exported to " .. dest, vim.log.levels.INFO)
    else
      vim.fn.setreg("+", md)
      vim.notify("Session Markdown transcript copied to '+' register", vim.log.levels.INFO)
    end
  else
    vim.notify("Unknown session subcommand: " .. tostring(sub), vim.log.levels.WARN)
  end
end

---@param action string
local function handle_rag(action)
  local rag = require("chatollama.context.rag")
  local sub = (action and action ~= "") and action or "status"

  if sub == "status" then
    local st = rag.stats()
    vim.notify(
      string.format("ChatOllama RAG | indexed_files=%d | chunks=%d", st.files or 0, st.chunks or 0),
      vim.log.levels.INFO
    )
  elseif sub == "clear" then
    rag.clear()
    vim.notify("ChatOllama RAG cache cleared", vim.log.levels.INFO)
  elseif sub == "index" then
    sidebar.set_status("indexing")
    rag.index_project({
      on_transition = function(msg)
        sidebar.set_status(msg)
      end,
      on_progress = function(done, total)
        sidebar.set_status(string.format("indexing %d/%d", done, total))
      end,
    }, function(res)
      sidebar.set_status(nil)
      if res.ok then
        vim.notify(
          string.format("RAG indexed %d file(s), %d chunk(s)", res.indexed_files or 0, res.total_chunks or 0),
          vim.log.levels.INFO
        )
      elseif res.fallback then
        vim.notify("ChatOllama RAG: " .. tostring(res.error), vim.log.levels.INFO)
      else
        vim.notify("ChatOllama RAG error: " .. tostring(res.error), vim.log.levels.WARN)
      end
    end)
  else
    vim.notify("Unknown rag subcommand: " .. tostring(sub), vim.log.levels.WARN)
  end
end

---@param opts? table
function M.dispatch(opts)
  ensure_setup()
  opts = opts or {}
  local fargs = opts.fargs or {}
  local subcmd = fargs[1] or "chat"

  if subcmd == "chat" then
    local prompt_text = table.concat(vim.list_slice(fargs, 2), " ")
    if prompt_text ~= "" then
      sidebar.open({ mode = "chat" })
      sidebar.send(prompt_text, { role = "chat" })
    else
      sidebar.toggle({ mode = "chat" })
    end
  elseif subcmd == "agent" then
    local prompt_text = table.concat(vim.list_slice(fargs, 2), " ")
    sidebar.open({ mode = "agent" })
    if prompt_text ~= "" then
      sidebar.send(prompt_text, { role = "agent" })
    end
  elseif subcmd == "edit" then
    local bufnr = vim.api.nvim_get_current_buf()
    local start_line, end_line, old_lines = get_target_range(bufnr, opts)
    local instruction = table.concat(vim.list_slice(fargs, 2), " ")
    if instruction ~= "" then
      run_edit_request(bufnr, start_line, end_line, old_lines, instruction)
    else
      picker.input({ prompt = "Edit instruction: " }, function(input_instr)
        if input_instr and vim.trim(input_instr) ~= "" then
          run_edit_request(bufnr, start_line, end_line, old_lines, vim.trim(input_instr))
        end
      end)
    end
  elseif subcmd == "run" then
    local template_id = fargs[2]
    local run_args = vim.list_slice(fargs, 3)
    if template_id and template_id ~= "" then
      execute_template(template_id, run_args, opts)
    else
      local items = prompts.list()
      picker.select(items, {
        prompt = "Run prompt template:",
        format_item = function(tpl)
          return string.format("[%s] %s — %s", tpl.source_layer, tpl.id, tpl.meta.title)
        end,
      }, function(choice)
        if choice then
          execute_template(choice.id, run_args, opts)
        end
      end)
    end
  elseif subcmd == "prompt" then
    prompts.dispatch(fargs[2], vim.list_slice(fargs, 3))
  elseif subcmd == "preset" then
    local target = fargs[2]
    if target and target ~= "" then
      local resolved, err = Config.set_preset(target)
      if not resolved then
        vim.notify("ChatOllama preset: " .. tostring(err), vim.log.levels.ERROR)
        return
      end
      sidebar.update_winbar()
      vim.notify("ChatOllama preset set to: " .. resolved, vim.log.levels.INFO)
    else
      picker.select(presets.list(), {
        prompt = "Select ChatOllama preset:",
        format_item = function(p)
          return string.format("%s — %s", p.name, p.description)
        end,
      }, function(choice)
        if choice then
          Config.set_preset(choice.name)
          sidebar.update_winbar()
          vim.notify("ChatOllama preset set to: " .. choice.name, vim.log.levels.INFO)
        end
      end)
    end
  elseif subcmd == "models" then
    ollama.health(function(res)
      if not res.ok then
        vim.notify("ChatOllama models error: " .. tostring(res.error), vim.log.levels.ERROR)
        return
      end
      local models = res.models or {}
      if #models == 0 then
        vim.notify("No Ollama models installed", vim.log.levels.WARN)
        return
      end
      local resident_map = {}
      for _, r in ipairs(res.running or {}) do
        if r.name then
          resident_map[r.name] = r
        end
      end
      picker.select(models, {
        prompt = "Select active chat model:",
        format_item = function(m)
          local tag = resident_map[m.name] and " [resident]" or ""
          local b = providers.check_ram_budget(m.size_mb, Config.options)
          local budget_tag = not b.ok and " [>RAM budget]" or ""
          return string.format("%s (%.1f MB)%s%s", m.name, m.size_mb or 0, tag, budget_tag)
        end,
      }, function(choice)
        if choice and Config.options.models and Config.options.models.chat then
          Config.options.models.chat.model = choice.name
          local b = providers.check_ram_budget(choice.size_mb, Config.options)
          if not b.ok and b.warning then
            vim.notify("ChatOllama: " .. b.warning, vim.log.levels.WARN)
          end
          sidebar.update_winbar({ model = choice.name, ram_mb = choice.size_mb })
          vim.notify("Active chat model: " .. choice.name, vim.log.levels.INFO)
          ollama.show_model(choice.name, function(show_res)
            local inf = Config.options and Config.options.inference
            if
              show_res.ok
              and show_res.info
              and type(show_res.info.context_length) == "number"
              and show_res.info.context_length > 0
              and inf
              and type(inf.num_ctx) == "number"
              and show_res.info.context_length < inf.num_ctx
            then
              inf.num_ctx = show_res.info.context_length
              sidebar.update_winbar({ model = choice.name })
              vim.notify(
                string.format("ChatOllama: capped num_ctx to %d (model context_length)", inf.num_ctx),
                vim.log.levels.INFO
              )
            end
          end)
        end
      end)
    end)
  elseif subcmd == "status" then
    local cfg = Config.options
    local inf = cfg.inference or {}
    local fallback = providers.detect_fallback_level(cfg)
    local tps = providers.last_metrics and providers.last_metrics.tokens_per_second or 0
    local msg = string.format(
      "ChatOllama status | preset=%s | policy=%s | ctx=%s | budget=%s MB | active_model=%s | fallback=%s | last_tok_s=%.1f",
      tostring(cfg.preset),
      tostring(inf.memory_policy),
      tostring(inf.num_ctx),
      tostring(inf.ram_budget_mb),
      tostring(providers.state.active_model or "none"),
      fallback,
      tps
    )
    vim.notify(msg, vim.log.levels.INFO)
  elseif subcmd == "stop" then
    sidebar.stop()
    providers.unload_all()
    vim.notify("ChatOllama stopped", vim.log.levels.INFO)
  elseif subcmd == "basket" then
    handle_basket(fargs[2] or "open", vim.list_slice(fargs, 3))
  elseif subcmd == "pm" then
    handle_pm(fargs[2] or "chat", vim.list_slice(fargs, 3), opts)
  elseif subcmd == "persona" then
    handle_persona(fargs[2] or "")
  elseif subcmd == "session" then
    handle_session(fargs[2] or "status", vim.list_slice(fargs, 3))
  elseif subcmd == "rag" then
    handle_rag(fargs[2] or "status")
  else
    local ext_cmd = require("chatollama.extensions").get_subcommand(subcmd)
    if ext_cmd and type(ext_cmd.run) == "function" then
      ext_cmd.run(vim.list_slice(fargs, 2), opts)
      return
    end
    local all_subs = vim.deepcopy(SUBCOMMANDS)
    for _, ec in ipairs(require("chatollama.extensions").list_subcommands()) do
      table.insert(all_subs, ec)
    end
    local valid = table.concat(all_subs, ", ")
    vim.notify(
      string.format("Unknown :ChatOllama subcommand '%s'. Valid: %s", tostring(subcmd), valid),
      vim.log.levels.WARN
    )
  end
end

---@param arglead string
---@param cmdline string
---@return string[]
function M.complete(arglead, cmdline)
  ensure_setup()
  local before = cmdline:gsub("^[%s%d,'<>%.%$%%+-]*:?[%s%d,'<>%.%$%%+-]*ChatOllama!?%s*", "")
  local ends_with_space = before:match("%s$") ~= nil
  local parts = vim.split(before, "%s+", { trimempty = true })

  if #parts == 0 or (#parts == 1 and not ends_with_space) then
    local all_subs = vim.deepcopy(SUBCOMMANDS)
    for _, ec in ipairs(require("chatollama.extensions").list_subcommands()) do
      table.insert(all_subs, ec)
    end
    return vim.tbl_filter(function(item)
      return vim.startswith(item, arglead)
    end, all_subs)
  end

  local subcmd = parts[1]
  if subcmd == "run" and (#parts == 1 or (#parts == 2 and not ends_with_space)) then
    local ids = {}
    for _, tpl in ipairs(prompts.list()) do
      if vim.startswith(tpl.id, arglead) then
        table.insert(ids, tpl.id)
      end
    end
    return ids
  elseif subcmd == "prompt" then
    if #parts == 1 or (#parts == 2 and not ends_with_space) then
      return vim.tbl_filter(function(item)
        return vim.startswith(item, arglead)
      end, PROMPT_SUBCOMMANDS)
    elseif (#parts == 2 and ends_with_space) or (#parts == 3 and not ends_with_space) then
      local psub = parts[2]
      if psub == "edit" or psub == "clone" or psub == "reset" or psub == "delete" then
        local ids = {}
        for _, tpl in ipairs(prompts.list()) do
          if vim.startswith(tpl.id, arglead) then
            table.insert(ids, tpl.id)
          end
        end
        return ids
      end
    end
  elseif subcmd == "preset" and (#parts == 1 or (#parts == 2 and not ends_with_space)) then
    local names = { "edge_8gb", "hackintosh_i5_7300u_8gb", "balanced_16gb", "custom" }
    return vim.tbl_filter(function(item)
      return vim.startswith(item, arglead)
    end, names)
  elseif subcmd == "basket" and (#parts == 1 or (#parts == 2 and not ends_with_space)) then
    return vim.tbl_filter(function(item)
      return vim.startswith(item, arglead)
    end, BASKET_SUBCOMMANDS)
  elseif subcmd == "pm" then
    if #parts == 1 or (#parts == 2 and not ends_with_space) then
      return vim.tbl_filter(function(item)
        return vim.startswith(item, arglead)
      end, PM_SUBCOMMANDS)
    elseif parts[2] == "action" and (#parts == 2 or (#parts == 3 and not ends_with_space)) then
      return vim.tbl_filter(function(item)
        return vim.startswith(item, arglead)
      end, PM_ACTIONS)
    end
  elseif subcmd == "persona" and (#parts == 1 or (#parts == 2 and not ends_with_space)) then
    local items = { "list", "clear" }
    for _, p in ipairs(collect_all_personas()) do
      table.insert(items, p.id)
    end
    return vim.tbl_filter(function(item)
      return vim.startswith(item, arglead)
    end, items)
  elseif subcmd == "session" and (#parts == 1 or (#parts == 2 and not ends_with_space)) then
    return vim.tbl_filter(function(item)
      return vim.startswith(item, arglead)
    end, SESSION_SUBCOMMANDS)
  elseif subcmd == "rag" and (#parts == 1 or (#parts == 2 and not ends_with_space)) then
    return vim.tbl_filter(function(item)
      return vim.startswith(item, arglead)
    end, RAG_SUBCOMMANDS)
  else
    local ext_cmd = require("chatollama.extensions").get_subcommand(subcmd)
    if ext_cmd and type(ext_cmd.complete) == "function" then
      return ext_cmd.complete(arglead, parts)
    end
  end

  return {}
end

return M

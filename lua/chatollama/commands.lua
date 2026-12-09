local Config = require("chatollama.config")
local presets = require("chatollama.presets")
local prompts = require("chatollama.prompts")
local providers = require("chatollama.providers")
local ollama = require("chatollama.providers.ollama")
local diff = require("chatollama.ui.diff")
local picker = require("chatollama.ui.picker")
local sidebar = require("chatollama.ui.sidebar")

local M = {}

local SUBCOMMANDS = { "chat", "agent", "edit", "run", "prompt", "preset", "models", "status", "stop" }
local PROMPT_SUBCOMMANDS = { "list", "new", "edit", "clone", "reset", "delete" }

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
  else
    local valid = table.concat(SUBCOMMANDS, ", ")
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
    return vim.tbl_filter(function(item)
      return vim.startswith(item, arglead)
    end, SUBCOMMANDS)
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
  end

  return {}
end

return M

local Config = require("chatollama.config")

local M = {}

local SEVERITY_MAP = {
  error = vim.diagnostic.severity.ERROR,
  warn = vim.diagnostic.severity.WARN,
  warning = vim.diagnostic.severity.WARN,
  info = vim.diagnostic.severity.INFO,
  hint = vim.diagnostic.severity.HINT,
}

local SEVERITY_LABEL = {
  [vim.diagnostic.severity.ERROR] = "ERROR",
  [vim.diagnostic.severity.WARN] = "WARN",
  [vim.diagnostic.severity.INFO] = "INFO",
  [vim.diagnostic.severity.HINT] = "HINT",
}

---@return string
local function get_word_under_cursor()
  return vim.fn.expand("<cword>")
end

---@param file string
---@param start_line integer
---@param end_line integer
---@return string?
local function read_file_lines(file, start_line, end_line)
  local lines = {}
  local f = io.open(file, "r")
  if not f then
    return nil
  end

  local line_num = 0
  for line in f:lines() do
    line_num = line_num + 1
    if line_num >= start_line and line_num <= end_line then
      table.insert(lines, line)
    end
    if line_num > end_line then
      break
    end
  end

  f:close()
  return table.concat(lines, "\n")
end

---@param location table
---@param max_lines integer
---@return { content?: string, file: string, line: integer }?
local function extract_definition(location, max_lines)
  local uri = location.uri or location.targetUri
  local range = location.range or location.targetSelectionRange or location.targetRange

  if not uri or not range then
    return nil
  end

  local file = vim.uri_to_fname(uri)
  local start_line = range.start.line + 1

  local content = read_file_lines(file, start_line, start_line + max_lines - 1)

  local cwd = vim.fn.getcwd()
  local relative_path = file
  if vim.startswith(file, cwd) then
    relative_path = file:sub(#cwd + 2)
  end

  return {
    content = content,
    file = relative_path,
    line = start_line,
  }
end

---@param callback? fun(item: table?)
function M.get_context(callback)
  local bufnr = vim.api.nvim_get_current_buf()
  local word = get_word_under_cursor()

  if word == "" then
    vim.notify("No symbol under cursor", vim.log.levels.WARN)
    if callback then
      callback(nil)
    end
    return
  end

  local clients = vim.lsp.get_clients({ bufnr = bufnr })
  if #clients == 0 then
    vim.notify("No LSP client attached to buffer", vim.log.levels.WARN)
    if callback then
      callback(nil)
    end
    return
  end

  local encoding = clients[1] and clients[1].offset_encoding or "utf-8"
  local params = vim.lsp.util.make_position_params(0, encoding)

  vim.lsp.buf_request(bufnr, "textDocument/definition", params, function(err, result, _, _)
    if err then
      vim.notify("LSP error: " .. vim.inspect(err), vim.log.levels.ERROR)
      if callback then
        callback(nil)
      end
      return
    end

    if not result or (type(result) == "table" and #result == 0) then
      vim.notify("No definition found for: " .. word, vim.log.levels.WARN)
      if callback then
        callback(nil)
      end
      return
    end

    local location = result
    if type(result) == "table" and result[1] then
      location = result[1]
    end

    local lsp_cfg = Config.options and Config.options.context and Config.options.context.lsp
    local max_lines = (lsp_cfg and lsp_cfg.max_lines) or 50

    local definition = extract_definition(location, max_lines)
    if not definition or not definition.content then
      vim.notify("Could not read definition for: " .. word, vim.log.levels.WARN)
      if callback then
        callback(nil)
      end
      return
    end

    local item = {
      type = "lsp",
      name = word,
      file = definition.file,
      line = definition.line,
      content = definition.content,
    }

    if callback then
      callback(item)
    end
  end)
end

---@param opts? { bufnr?: integer, severity?: string|integer, limit?: integer }
---@return { items: table[], truncated: boolean, total: integer, formatted: string }
function M.get_diagnostics(opts)
  opts = opts or {}
  local limit = math.max(1, math.floor(tonumber(opts.limit) or 25))
  local diag_opts = {}

  if type(opts.severity) == "string" then
    local mapped = SEVERITY_MAP[opts.severity:lower()]
    if mapped then
      diag_opts.severity = mapped
    end
  elseif type(opts.severity) == "number" then
    diag_opts.severity = opts.severity
  end

  local raw = vim.diagnostic.get(opts.bufnr, diag_opts)
  local total = #raw
  local items = {}
  local lines = {}

  for i = 1, math.min(total, limit) do
    local d = raw[i]
    local fname = d.bufnr and vim.api.nvim_buf_is_valid(d.bufnr) and vim.api.nvim_buf_get_name(d.bufnr) or ""
    if fname == "" then
      fname = string.format("buf:%s", tostring(d.bufnr))
    end
    local sev = SEVERITY_LABEL[d.severity] or "INFO"
    local line_no = (d.lnum or 0) + 1
    local col_no = (d.col or 0) + 1
    local entry = {
      file = fname,
      line = line_no,
      col = col_no,
      severity = sev,
      source = d.source or "",
      message = d.message or "",
    }
    table.insert(items, entry)
    table.insert(lines, string.format("[%s] %s:%d:%d %s", sev, fname, line_no, col_no, entry.message))
  end

  return {
    items = items,
    total = total,
    truncated = total > limit,
    formatted = #lines > 0 and table.concat(lines, "\n") or "No diagnostics found.",
  }
end

return M

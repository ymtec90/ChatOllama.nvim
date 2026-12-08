local M = {}

local REQUIRED_FIELDS = { "id", "title", "category", "mode" }

local ALLOWED_CATEGORIES = {
  coding = true,
  agent = true,
  diagnostics = true,
  writing = true,
  persona = true,
}

local ALLOWED_MODES = {
  chat = true,
  edit = true,
  agent = true,
  inline = true,
}

---@param s string
---@return string
local function trim(s)
  return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

---@param raw string
---@return any
local function parse_scalar(raw)
  local s = trim(raw)
  if s == "" then
    return ""
  end

  local dq = s:match('^"(.*)"$')
  if dq ~= nil then
    return dq
  end
  local sq = s:match("^'(.*)'$")
  if sq ~= nil then
    return sq
  end

  if s == "true" then
    return true
  end
  if s == "false" then
    return false
  end

  if s:match("^%-?%d+%.?%d*$") then
    local n = tonumber(s)
    if n ~= nil then
      return n
    end
  end

  if s == "[]" then
    return {}
  end

  local inner = s:match("^%[(.*)%]$")
  if inner ~= nil then
    local items = {}
    for part in inner:gmatch("[^,]+") do
      local item = parse_scalar(part)
      if item ~= "" then
        table.insert(items, item)
      end
    end
    return items
  end

  return s
end

---@param value any
---@param path_key string
---@param line_no integer
---@param errors { line: integer, message: string }[]
local function check_no_external_urls(value, path_key, line_no, errors)
  if type(value) == "string" then
    if value:match("https?://") then
      table.insert(errors, {
        line = line_no,
        message = string.format("External URL not allowed in frontmatter key '%s'", path_key),
      })
    end
  elseif type(value) == "table" then
    for k, v in pairs(value) do
      check_no_external_urls(v, path_key .. "." .. tostring(k), line_no, errors)
    end
  end
end

---@param text string
---@return { meta: table, body: string, errors: { line: integer, message: string }[], line_map: table<string, integer> }
function M.parse(text)
  local normalized = (text or ""):gsub("\r\n", "\n")
  local lines = vim.split(normalized, "\n", { plain = true })
  local errors = {}
  local meta = {}
  local line_map = {}

  if lines[1] ~= "---" then
    table.insert(errors, { line = 1, message = "Missing opening YAML frontmatter delimiter '---'" })
    return { meta = meta, body = normalized, errors = errors, line_map = line_map }
  end

  local closing_idx = nil
  for i = 2, #lines do
    if lines[i] == "---" then
      closing_idx = i
      break
    end
  end

  if not closing_idx then
    table.insert(errors, { line = 1, message = "Missing closing YAML frontmatter delimiter '---'" })
    return { meta = meta, body = "", errors = errors, line_map = line_map }
  end

  local body_lines = {}
  for i = closing_idx + 1, #lines do
    table.insert(body_lines, lines[i])
  end
  local body = table.concat(body_lines, "\n")

  local current_key = nil
  local current_item = nil

  for i = 2, closing_idx - 1 do
    local raw_line = lines[i]
    if not raw_line:match("^%s*$") and not raw_line:match("^%s*#") then
      local indent = #(raw_line:match("^(%s*)") or "")
      local content = raw_line:sub(indent + 1)

      if indent == 0 then
        local key, val = content:match("^([a-zA-Z_][a-zA-Z0-9_]*)%s*:%s*(.*)$")
        if not key then
          table.insert(errors, { line = i, message = "Invalid YAML line: " .. content })
          current_key = nil
          current_item = nil
        else
          line_map[key] = i
          if trim(val) == "" then
            meta[key] = {}
            current_key = key
            current_item = nil
          else
            meta[key] = parse_scalar(val)
            current_key = nil
            current_item = nil
          end
        end
      else
        if not current_key or type(meta[current_key]) ~= "table" then
          table.insert(errors, { line = i, message = "Unexpected indentation in YAML frontmatter" })
        else
          local list_rest = content:match("^%-%s*(.*)$")
          if list_rest ~= nil then
            local ik, iv = list_rest:match("^([a-zA-Z_][a-zA-Z0-9_]*)%s*:%s*(.*)$")
            if ik then
              local obj = { [ik] = parse_scalar(iv) }
              table.insert(meta[current_key], obj)
              current_item = obj
            else
              table.insert(meta[current_key], parse_scalar(list_rest))
              current_item = nil
            end
          else
            local mk, mv = content:match("^([a-zA-Z_][a-zA-Z0-9_]*)%s*:%s*(.*)$")
            if mk then
              if current_item then
                current_item[mk] = parse_scalar(mv)
              else
                meta[current_key][mk] = parse_scalar(mv)
              end
            else
              table.insert(errors, { line = i, message = "Invalid nested YAML entry: " .. content })
            end
          end
        end
      end
    end
  end

  return {
    meta = meta,
    body = body,
    errors = errors,
    line_map = line_map,
  }
end

---@param cat any
---@return boolean
function M.is_valid_category(cat)
  return type(cat) == "string" and ALLOWED_CATEGORIES[cat] == true
end

---@param meta table
---@param body string
---@param line_map? table<string, integer>
---@return { ok: boolean, errors: { line: integer, message: string }[] }
function M.validate(meta, body, line_map)
  local errors = {}
  line_map = line_map or {}

  for _, req in ipairs(REQUIRED_FIELDS) do
    local val = meta[req]
    if val == nil or val == "" then
      table.insert(errors, {
        line = line_map[req] or 1,
        message = string.format("Missing required field '%s'", req),
      })
    elseif type(val) ~= "string" then
      table.insert(errors, {
        line = line_map[req] or 1,
        message = string.format("Field '%s' must be a string", req),
      })
    end
  end

  if type(meta.id) == "string" and meta.id ~= "" then
    if not meta.id:match("^[a-z0-9_]+$") then
      table.insert(errors, {
        line = line_map.id or 1,
        message = string.format("Invalid id '%s' (must match ^[a-z0-9_]+$)", meta.id),
      })
    end
  end

  if type(meta.category) == "string" and meta.category ~= "" and not ALLOWED_CATEGORIES[meta.category] then
    table.insert(errors, {
      line = line_map.category or 1,
      message = string.format("Invalid category '%s'", meta.category),
    })
  end

  if type(meta.mode) == "string" and meta.mode ~= "" and not ALLOWED_MODES[meta.mode] then
    table.insert(errors, {
      line = line_map.mode or 1,
      message = string.format("Invalid mode '%s'", meta.mode),
    })
  end

  for k, v in pairs(meta) do
    check_no_external_urls(v, tostring(k), line_map[k] or 1, errors)
  end

  if type(body) ~= "string" or body:match("^%s*$") then
    table.insert(errors, {
      line = 1,
      message = "Prompt body cannot be empty",
    })
  else
    check_no_external_urls(body, "body", 1, errors)
  end

  return {
    ok = #errors == 0,
    errors = errors,
  }
end

---@param body string
---@param vars? table<string, any>
---@param meta? table
---@return string
function M.render(body, vars, meta)
  local lookup = {}

  if type(meta) == "table" and type(meta.variables) == "table" then
    for _, v in ipairs(meta.variables) do
      if type(v) == "table" and v.name and v.default ~= nil then
        lookup[v.name] = v.default
      end
    end
  end

  if type(vars) == "table" then
    for k, v in pairs(vars) do
      if v ~= nil then
        lookup[k] = v
      end
    end
  end

  local rendered = (body or ""):gsub("{{([%w_]+)}}", function(key)
    local val = lookup[key]
    if val == nil then
      return ""
    end
    return tostring(val)
  end)

  return vim.trim(rendered)
end

---@param opts { id: string, title?: string, category?: string, mode?: string, strategy?: string, model_role?: string, description?: string }
---@return string
function M.skeleton(opts)
  local id = opts.id
  local title = opts.title or id:gsub("_", " "):gsub("^%l", string.upper)
  local category = opts.category or "coding"
  local mode = opts.mode or "chat"
  local strategy = opts.strategy or (mode == "edit" and "diff_inline" or "display")
  local model_role = opts.model_role or (mode == "agent" and "agent" or (mode == "edit" and "edit" or "chat"))
  local description = opts.description or "Custom prompt template"

  return table.concat({
    "---",
    "id: " .. id,
    "title: " .. title,
    "category: " .. category,
    "mode: " .. mode,
    "strategy: " .. strategy,
    "model_role: " .. model_role,
    "tools: []",
    "description: " .. description,
    "variables:",
    "  - name: filetype",
    "    source: buffer_filetype",
    "  - name: input",
    "    source: selection_or_buffer",
    "params:",
    "  temperature: 0.2",
    "---",
    "Analyze the {{filetype}} input below and respond concisely:",
    "",
    "{{input}}",
    "",
  }, "\n")
end

return M

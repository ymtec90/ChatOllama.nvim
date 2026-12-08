local M = {}

local REQUIRED_FIELDS = { "id", "title", "category", "mode" }
local ALLOWED_CATEGORIES = { coding = true, agent = true, diagnostics = true, writing = true, persona = true }
local ALLOWED_MODES = { chat = true, edit = true, agent = true, inline = true }
local KNOWN_PLACEHOLDERS = {
  input = true,
  filetype = true,
  diagnostic = true,
  diagnostics = true,
  selection = true,
  file = true,
  lang = true,
}

---@param text string
---@return table?, string?, string?
local function split_frontmatter(text)
  local normalized = text:gsub("\r\n", "\n")
  if not normalized:match("^%-%-%-\n") then
    return nil, nil, "Missing opening YAML frontmatter delimiter '---'"
  end

  local fm_block, body = normalized:match("^%-%-%-\n(.-)\n%-%-%-\n(.*)$")
  if not fm_block then
    fm_block = normalized:match("^%-%-%-\n(.-)\n%-%-%-$")
    body = ""
  end
  if not fm_block then
    return nil, nil, "Missing closing YAML frontmatter delimiter '---'"
  end

  local fields = {}
  for line in fm_block:gmatch("[^\n]+") do
    if not line:match("^%s*#") and not line:match("^%s*$") then
      local key, val = line:match("^([a-zA-Z_][a-zA-Z0-9_]*)%s*:%s*(.*)$")
      if key then
        val = val:gsub("^%s+", ""):gsub("%s+$", "")
        val = val:gsub('^"(.*)"$', "%1"):gsub("^'(.*)'$", "%1")
        fields[key] = val
      end
    end
  end

  return fields, body, nil
end

---@param dir string
---@return boolean, string[]
function M.validate_dir(dir)
  local errors = {}

  if vim.fn.isdirectory(dir) == 0 then
    return true, errors
  end

  local files = vim.fn.globpath(dir, "**/*.md", false, true)
  table.sort(files)

  local seen_ids = {}
  for _, filepath in ipairs(files) do
    local fd = io.open(filepath, "r")
    if not fd then
      table.insert(errors, string.format("%s: unable to read file", filepath))
    else
      local content = fd:read("*a")
      fd:close()

      local fields, body, err = split_frontmatter(content)
      if err or not fields then
        table.insert(errors, string.format("%s: %s", filepath, err or "invalid frontmatter"))
      else
        for _, req in ipairs(REQUIRED_FIELDS) do
          if not fields[req] or fields[req] == "" then
            table.insert(errors, string.format("%s: missing required field '%s'", filepath, req))
          end
        end

        if fields.id and fields.id ~= "" then
          if not fields.id:match("^[a-z0-9_]+$") then
            table.insert(errors, string.format("%s: invalid id '%s' (must match ^[a-z0-9_]+$)", filepath, fields.id))
          end
          if seen_ids[fields.id] then
            table.insert(
              errors,
              string.format("%s: duplicate id '%s' (already defined in %s)", filepath, fields.id, seen_ids[fields.id])
            )
          else
            seen_ids[fields.id] = filepath
          end
        end

        if fields.category and fields.category ~= "" and not ALLOWED_CATEGORIES[fields.category] then
          table.insert(errors, string.format("%s: invalid category '%s'", filepath, fields.category))
        end

        if fields.mode and fields.mode ~= "" and not ALLOWED_MODES[fields.mode] then
          table.insert(errors, string.format("%s: invalid mode '%s'", filepath, fields.mode))
        end

        for key, val in pairs(fields) do
          if val:match("https?://") then
            table.insert(errors, string.format("%s: external URL not allowed in frontmatter key '%s'", filepath, key))
          end
        end

        if not body or body:match("^%s*$") then
          table.insert(errors, string.format("%s: prompt body cannot be empty", filepath))
        else
          if body:match("https?://") then
            table.insert(errors, string.format("%s: external URL not allowed in prompt body", filepath))
          end
          for ph in body:gmatch("{{([%w_]+)}}") do
            if not KNOWN_PLACEHOLDERS[ph] then
              table.insert(errors, string.format("%s: unknown placeholder '{{%s}}'", filepath, ph))
            end
          end
        end
      end
    end
  end

  return #errors == 0, errors
end

local function is_cli_entry()
  return type(arg) == "table" and type(arg[0]) == "string" and arg[0]:match("validate_prompts%.lua$") ~= nil
end

if is_cli_entry() then
  local dir = (arg and arg[1]) or (vim.fn.getcwd() .. "/prompts")
  local ok, errors = M.validate_dir(dir)
  if not ok then
    for _, err in ipairs(errors) do
      io.stderr:write("ERROR: " .. err .. "\n")
    end
    vim.cmd("cquit 1")
  else
    local count = 0
    if vim.fn.isdirectory(dir) == 1 then
      count = #vim.fn.globpath(dir, "**/*.md", false, true)
    end
    io.stdout:write(string.format("Prompt validation OK (%d template(s) checked in %s)\n", count, dir))
  end
end

return M

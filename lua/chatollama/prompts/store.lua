local Config = require("chatollama.config")
local frontmatter = require("chatollama.prompts.frontmatter")

local M = {}

local DIAG_NS = vim.api.nvim_create_namespace("ChatOllamaPromptsDiagnostics")
local AUGROUP_NAME = "ChatOllamaPromptsHotReload"

---@type table<string, table>
local registry = {}

---@type table[]
local load_errors = {}

---@type boolean
local loaded = false

---@type table?
local last_opts = nil

---@return string
function M.default_builtin_dir()
  local src = debug.getinfo(1, "S").source
  local path = src:sub(1, 1) == "@" and src:sub(2) or src
  local root = vim.fn.fnamemodify(path, ":p:h:h:h:h")
  return root .. "/prompts"
end

---@return string
function M.default_user_dir()
  return vim.fn.stdpath("config") .. "/chatollama/prompts"
end

---@return string
function M.default_project_dir()
  return vim.fn.getcwd() .. "/.chatollama/prompts"
end

---@param opts? table
---@return { builtin_dir: string, extension_dirs: string[], user_dir: string, project_dir: string, enable_project_dir: boolean }
local function resolve_dirs(opts)
  opts = opts or last_opts or {}
  local cfg_prompts = (Config.options and Config.options.prompts) or {}
  local enable_project = opts.enable_project_dir
  if enable_project == nil then
    enable_project = cfg_prompts.enable_project_dir == true
  end

  local ext_dirs = opts.extension_dirs
  if ext_dirs == nil then
    local extensions = require("chatollama.extensions")
    ext_dirs = extensions.get_prompt_dirs()
  end

  return {
    builtin_dir = opts.builtin_dir or M.default_builtin_dir(),
    extension_dirs = ext_dirs or {},
    user_dir = opts.user_dir or M.default_user_dir(),
    project_dir = opts.project_dir or M.default_project_dir(),
    enable_project_dir = enable_project,
  }
end

---@param filepath string
---@return string?
local function read_file(filepath)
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
local function write_file(filepath, content)
  vim.fn.mkdir(vim.fn.fnamemodify(filepath, ":h"), "p")
  local fd, err = io.open(filepath, "w")
  if not fd then
    return false, tostring(err)
  end
  fd:write(content)
  fd:close()
  return true, nil
end

---@param dir string
---@param layer "builtin"|"extension"|"user"|"project"
local function scan_layer(dir, layer)
  if not dir or dir == "" or vim.fn.isdirectory(dir) == 0 then
    return
  end

  local files = vim.fn.globpath(dir, "**/*.md", false, true)
  table.sort(files)

  for _, filepath in ipairs(files) do
    local content = read_file(filepath)
    if not content then
      table.insert(load_errors, { path = filepath, layer = layer, message = "Unable to read file" })
    else
      local parsed = frontmatter.parse(content)
      local validation = frontmatter.validate(parsed.meta, parsed.body, parsed.line_map)
      local all_errs = {}
      for _, e in ipairs(parsed.errors) do
        table.insert(all_errs, e)
      end
      for _, e in ipairs(validation.errors) do
        table.insert(all_errs, e)
      end

      if #all_errs > 0 then
        for _, e in ipairs(all_errs) do
          table.insert(load_errors, {
            path = filepath,
            layer = layer,
            line = e.line,
            message = e.message,
          })
        end
      else
        local id = parsed.meta.id
        local prev = registry[id]
        local builtin_path = prev and prev.builtin_path or (layer == "builtin" and filepath or nil)
        local user_path = prev and prev.user_path or (layer == "user" and filepath or nil)
        if layer == "user" then
          user_path = filepath
        end

        registry[id] = {
          id = id,
          meta = parsed.meta,
          body = parsed.body,
          source_layer = layer,
          path = filepath,
          builtin_path = builtin_path,
          user_path = user_path,
        }
      end
    end
  end
end

---@param opts? table
---@return table<string, table>, table[]
function M.reload(opts)
  if opts ~= nil then
    last_opts = vim.deepcopy(opts)
  end
  local dirs = resolve_dirs(opts)

  registry = {}
  load_errors = {}

  scan_layer(dirs.builtin_dir, "builtin")
  for _, ext_dir in ipairs(dirs.extension_dirs or {}) do
    scan_layer(ext_dir, "extension")
  end
  scan_layer(dirs.user_dir, "user")
  if dirs.enable_project_dir then
    scan_layer(dirs.project_dir, "project")
  end

  loaded = true
  return registry, load_errors
end

---@return table[]
function M.get_errors()
  if not loaded then
    M.reload()
  end
  return vim.deepcopy(load_errors)
end

---@param filter? { category?: string, mode?: string, source_layer?: string }
---@return table[]
function M.list(filter)
  if not loaded then
    M.reload()
  end
  filter = filter or {}

  local items = {}
  for _, tpl in pairs(registry) do
    local matches = true
    if filter.category and tpl.meta.category ~= filter.category then
      matches = false
    end
    if filter.mode and tpl.meta.mode ~= filter.mode then
      matches = false
    end
    if filter.source_layer and tpl.source_layer ~= filter.source_layer then
      matches = false
    end
    if matches then
      table.insert(items, tpl)
    end
  end

  table.sort(items, function(a, b)
    return a.id < b.id
  end)

  return items
end

---@param id string
---@return table?
function M.get(id)
  if not loaded then
    M.reload()
  end
  return registry[id]
end

---@param id string
---@param vars? table<string, any>
---@return string?, table|string?
function M.render(id, vars)
  local tpl = M.get(id)
  if not tpl then
    return nil, string.format("Prompt template '%s' not found", tostring(id))
  end
  return frontmatter.render(tpl.body, vars, tpl.meta), tpl
end

---@param id string
---@param opts? table
---@return string?, string?
function M.copy_on_write(id, opts)
  local tpl = M.get(id)
  if not tpl then
    return nil, string.format("Prompt template '%s' not found", tostring(id))
  end

  if tpl.source_layer ~= "builtin" and tpl.source_layer ~= "extension" then
    return tpl.path, nil
  end

  local dirs = resolve_dirs(opts)
  local category = tpl.meta.category or "coding"
  local dest = string.format("%s/%s/%s.md", dirs.user_dir, category, id)
  local content = read_file(tpl.path)
  if not content then
    return nil, string.format("Unable to read builtin template '%s'", tpl.path)
  end

  local ok, werr = write_file(dest, content)
  if not ok then
    return nil, werr
  end

  M.reload(opts)
  return dest, nil
end

---@param content string
---@param key string
---@param value string
---@return string
local function replace_fm_field(content, key, value)
  return (
    content:gsub("^(%-%-%-\r?\n.-)" .. key .. ":%s*[^\r\n]+", function(prefix)
      return prefix .. key .. ": " .. value
    end, 1)
  )
end

---@param id string
---@param category? string
---@param opts? table
---@return string?, string?
function M.create(id, category, opts)
  if type(id) ~= "string" or not id:match("^[a-z0-9_]+$") then
    return nil, string.format("Invalid template id '%s' (must match ^[a-z0-9_]+$)", tostring(id))
  end

  local cat = category or "coding"
  if not frontmatter.is_valid_category(cat) then
    return nil, string.format("Invalid template category '%s'", tostring(cat))
  end

  local dirs = resolve_dirs(opts)
  local dest = string.format("%s/%s/%s.md", dirs.user_dir, cat, id)

  if vim.fn.filereadable(dest) == 1 then
    return nil, string.format("User template already exists at %s", dest)
  end

  local content = frontmatter.skeleton({
    id = id,
    category = cat,
    title = opts and opts.title,
    mode = opts and opts.mode,
    description = opts and opts.description,
  })

  local ok, werr = write_file(dest, content)
  if not ok then
    return nil, werr
  end

  M.reload(opts)
  return dest, nil
end

---@param src_id string
---@param dst_id string
---@param opts? table
---@return string?, string?
function M.clone(src_id, dst_id, opts)
  if type(dst_id) ~= "string" or not dst_id:match("^[a-z0-9_]+$") then
    return nil, string.format("Invalid destination id '%s' (must match ^[a-z0-9_]+$)", tostring(dst_id))
  end

  local src = M.get(src_id)
  if not src then
    return nil, string.format("Source prompt template '%s' not found", tostring(src_id))
  end

  local dirs = resolve_dirs(opts)
  local cat = (opts and opts.category) or src.meta.category or "coding"
  if not frontmatter.is_valid_category(cat) then
    return nil, string.format("Invalid template category '%s'", tostring(cat))
  end

  local dest = string.format("%s/%s/%s.md", dirs.user_dir, cat, dst_id)
  if vim.fn.filereadable(dest) == 1 then
    return nil, string.format("Destination template already exists at %s", dest)
  end

  local content = read_file(src.path)
  if not content then
    return nil, string.format("Unable to read source template '%s'", src.path)
  end

  local updated = replace_fm_field(content, "id", dst_id)
  if opts and opts.category then
    updated = replace_fm_field(updated, "category", cat)
  end
  if opts and opts.title then
    updated = replace_fm_field(updated, "title", opts.title)
  end

  local ok, werr = write_file(dest, updated)
  if not ok then
    return nil, werr
  end

  M.reload(opts)
  return dest, nil
end

---@param id string
---@param opts? table
---@return boolean, string?
function M.reset(id, opts)
  local tpl = M.get(id)
  if not tpl then
    return false, string.format("Prompt template '%s' not found", tostring(id))
  end
  if not tpl.builtin_path then
    return false, string.format("Prompt template '%s' has no builtin definition to restore", id)
  end
  if tpl.source_layer == "builtin" and not tpl.user_path then
    return false, string.format("Prompt template '%s' is already using builtin definition", id)
  end

  local target = tpl.user_path or (tpl.source_layer == "user" and tpl.path or nil)
  if not target or vim.fn.filereadable(target) == 0 then
    return false, string.format("No user override file found for '%s'", id)
  end

  local ok, err = os.remove(target)
  if not ok then
    return false, tostring(err)
  end

  M.reload(opts)
  return true, nil
end

---@param id string
---@param opts? table
---@return boolean, string?
function M.delete(id, opts)
  local tpl = M.get(id)
  if not tpl then
    return false, string.format("Prompt template '%s' not found", tostring(id))
  end
  if tpl.source_layer == "builtin" then
    return false, "Cannot delete builtin prompt template"
  end
  if tpl.source_layer == "extension" then
    return false, "Cannot delete extension prompt template"
  end
  if tpl.source_layer == "project" then
    return false, "Cannot delete project-layer template via user store delete"
  end

  local ok, err = os.remove(tpl.path)
  if not ok then
    return false, tostring(err)
  end

  M.reload(opts)
  return true, nil
end

---@param bufnr integer
---@return boolean, { line: integer, message: string }[]
function M.validate_buffer(bufnr)
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local parsed = frontmatter.parse(table.concat(lines, "\n"))
  local validation = frontmatter.validate(parsed.meta, parsed.body, parsed.line_map)

  local all_errs = {}
  for _, e in ipairs(parsed.errors) do
    table.insert(all_errs, e)
  end
  for _, e in ipairs(validation.errors) do
    table.insert(all_errs, e)
  end

  local diags = {}
  for _, e in ipairs(all_errs) do
    table.insert(diags, {
      lnum = math.max(0, (e.line or 1) - 1),
      col = 0,
      severity = vim.diagnostic.severity.ERROR,
      source = "chatollama.prompts",
      message = e.message,
    })
  end

  vim.diagnostic.set(DIAG_NS, bufnr, diags)
  return #all_errs == 0, all_errs
end

---@param opts? table
---@return integer
function M.setup_hot_reload(opts)
  if opts ~= nil then
    last_opts = vim.deepcopy(opts)
  end
  local dirs = resolve_dirs(opts)
  local group = vim.api.nvim_create_augroup(AUGROUP_NAME, { clear = true })

  local patterns = {
    vim.fs.normalize(dirs.user_dir) .. "/**/*.md",
  }
  if dirs.enable_project_dir then
    table.insert(patterns, vim.fs.normalize(dirs.project_dir) .. "/**/*.md")
  end

  vim.api.nvim_create_autocmd("BufWritePost", {
    group = group,
    pattern = patterns,
    callback = function(ev)
      M.validate_buffer(ev.buf)
      M.reload(last_opts)
    end,
  })

  return group
end

return M

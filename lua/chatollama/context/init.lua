local Config = require("chatollama.config")
local policy = require("chatollama.agent.policy")
local lsp = require("chatollama.context.lsp")
local project = require("chatollama.context.project")

local M = {}

---@type table<string, table>
M.refs = {}

---@param ref string
---@param item table
function M.add(ref, item)
  M.refs[ref] = item
end

---@param ref string
---@return table?
function M.get(ref)
  return M.refs[ref]
end

---@param ref string
function M.remove(ref)
  M.refs[ref] = nil
end

function M.clear()
  M.refs = {}
end

---@param item table
---@return string
function M.make_ref(item)
  if item.type == "lsp" then
    return string.format("@%s:%d", item.file or item.name, item.line or 0)
  elseif item.type == "project" then
    return "@" .. item.name
  elseif item.type == "file" then
    return "@" .. (item.file or item.name)
  end
  return "@unknown"
end

---@param item table
---@return string
local function format_item(item)
  local content = item.content or ""
  if item.type == "lsp" then
    local location = item.file or "unknown"
    if item.line then
      location = location .. ":" .. item.line
    end
    return string.format("# %s (%s)\n```\n%s\n```", item.name or "unknown", location, content)
  elseif item.type == "project" then
    return string.format("# Project: %s\n%s", item.name or "unknown", content)
  elseif item.type == "file" then
    return string.format("# File: %s\n```\n%s\n```", item.file or item.name or "unknown", content)
  end
  return content
end

---@param text? string
---@return string?, string?
function M.expand_refs(text)
  if not text or text == "" then
    return text, text
  end

  local refs_content = {}
  local seen = {}

  for ref in text:gmatch("@[^%s]+") do
    if M.refs[ref] and not seen[ref] then
      seen[ref] = true
      table.insert(refs_content, format_item(M.refs[ref]))
    end
  end

  if #refs_content == 0 then
    return text, text
  end

  local context_block = table.concat(refs_content, "\n\n")
  local api_text = context_block .. "\n\n---\n\n" .. text

  return api_text, text
end

---@param path string
---@param opts? { workspace_root?: string, max_lines?: integer }
---@return string?, string?
local function read_workspace_file(path, opts)
  local root = policy.get_workspace_root(opts)
  local safe_path, err = policy.resolve_safe_path(path, root)
  if not safe_path then
    return nil, err
  end
  local fd = io.open(safe_path, "r")
  if not fd then
    return nil, string.format("Unable to open '%s'", path)
  end
  local lines = {}
  local limit = (opts and opts.max_lines) or 150
  local count = 0
  for line in fd:lines() do
    count = count + 1
    if count > limit then
      table.insert(lines, "...[truncated]")
      break
    end
    table.insert(lines, line)
  end
  fd:close()
  return table.concat(lines, "\n"), nil
end

---@param query string
---@param root string
---@return string
local function search_workspace(query, root)
  local cmd
  if vim.fn.executable("rg") == 1 then
    cmd = { "rg", "--vimgrep", "--no-heading", "--smart-case", "--max-count", "30", "--", query, root }
  else
    cmd = { "grep", "-rnI", "-m", "31", "--exclude-dir=.git", "--exclude-dir=node_modules", "--", query, root }
  end
  local ok, res = pcall(function()
    return vim.system(cmd, { text = true, timeout = 5000 }):wait()
  end)
  if not ok or not res or (res.code ~= 0 and res.code ~= 1) then
    return "Search failed"
  end
  local lines = vim.split(vim.trim(res.stdout or ""), "\n", { plain = true, trimempty = true })
  if #lines == 0 then
    return string.format("No matches for '%s'", query)
  end
  if #lines > 30 then
    lines = vim.list_slice(lines, 1, 30)
    table.insert(lines, "...[truncated to 30 matches]")
  end
  return table.concat(lines, "\n")
end

---@class ChatOllamaContextOpts
---@field bufnr? integer
---@field workspace_root? string
---@field skip_search? boolean
---@field on_transition? fun(msg: string)

---@param text? string
---@param opts? ChatOllamaContextOpts
---@return { label: string, content: string }[]
function M.build_context_blocks(text, opts)
  opts = opts or {}
  if type(text) ~= "string" or text == "" then
    return {}
  end

  local blocks = {}
  local seen = {}
  local root = policy.get_workspace_root(opts)
  local bufnr = opts.bufnr or vim.api.nvim_get_current_buf()

  for token in text:gmatch("@[^%s]+") do
    if not seen[token] then
      seen[token] = true
      if M.refs[token] then
        table.insert(blocks, { label = token, content = format_item(M.refs[token]) })
      elseif token == "@buffer" and vim.api.nvim_buf_is_valid(bufnr) then
        local name = vim.api.nvim_buf_get_name(bufnr)
        local lines = vim.api.nvim_buf_get_lines(bufnr, 0, 150, false)
        table.insert(blocks, {
          label = string.format("@buffer (%s)", name ~= "" and name or "unnamed"),
          content = table.concat(lines, "\n"),
        })
      elseif token == "@selection" and vim.api.nvim_buf_is_valid(bufnr) then
        local s_row = vim.api.nvim_buf_get_mark(bufnr, "<")[1]
        local e_row = vim.api.nvim_buf_get_mark(bufnr, ">")[1]
        if s_row > 0 and e_row >= s_row then
          local lines = vim.api.nvim_buf_get_lines(bufnr, s_row - 1, math.min(e_row, s_row + 149), false)
          table.insert(blocks, { label = "@selection", content = table.concat(lines, "\n") })
        end
      elseif token == "@diagnostics" then
        local diag_res = lsp.get_diagnostics({ bufnr = vim.api.nvim_buf_is_valid(bufnr) and bufnr or nil })
        table.insert(blocks, { label = "@diagnostics", content = diag_res.formatted })
      elseif token == "@project" then
        local ctx_file = project.find_context_file()
        local summary = project.generate_summary()
        local parts = {}
        if summary then
          table.insert(parts, summary)
        end
        if ctx_file then
          table.insert(parts, string.format("# %s\n%s", ctx_file.name, ctx_file.content))
        end
        if #parts > 0 then
          table.insert(blocks, { label = "@project", content = table.concat(parts, "\n\n") })
        end
      elseif token == "@lsp" then
        for _, item in pairs(M.refs) do
          if item.type == "lsp" then
            table.insert(blocks, { label = "@lsp", content = format_item(item) })
          end
        end
      elseif token == "@basket" then
        local basket = require("chatollama.context.basket")
        for _, b in ipairs(basket.build_context_blocks({ workspace_root = root })) do
          table.insert(blocks, b)
        end
      elseif vim.startswith(token, "@file:") then
        local fpath = token:sub(7)
        local content, err = read_workspace_file(fpath, { workspace_root = root })
        if content then
          table.insert(blocks, { label = token, content = content })
        elseif err then
          table.insert(blocks, { label = token, content = "Error: " .. err })
        end
      elseif vim.startswith(token, "@search:") and not opts.skip_search then
        local query = token:sub(9)
        if query ~= "" then
          table.insert(blocks, { label = token, content = search_workspace(query, root) })
        end
      else
        local extensions = require("chatollama.extensions")
        local ext_blocks = extensions.resolve_context_token(token, { workspace_root = root, bufnr = bufnr })
        if type(ext_blocks) == "table" then
          for _, b in ipairs(ext_blocks) do
            if type(b) == "table" and b.content then
              table.insert(blocks, { label = b.label or token, content = tostring(b.content) })
            end
          end
        end
      end
    end
  end

  local cfg_basket = Config.options and Config.options.basket
  if cfg_basket and cfg_basket.auto_attach == true and not seen["@basket"] then
    local basket = require("chatollama.context.basket")
    if basket.count({ workspace_root = root }) > 0 then
      for _, b in ipairs(basket.build_context_blocks({ workspace_root = root })) do
        table.insert(blocks, b)
      end
    end
  end

  return blocks
end

---@param text? string
---@param opts? ChatOllamaContextOpts
---@param cb fun(blocks: { label: string, content: string }[])
---@return { cancel: fun() }
function M.build_context_blocks_async(text, opts, cb)
  opts = opts or {}
  if type(text) ~= "string" or text == "" then
    cb({})
    return { cancel = function() end }
  end

  local search_tokens = {}
  local seen_search = {}
  for token in text:gmatch("@[^%s]+") do
    if vim.startswith(token, "@search:") and not seen_search[token] then
      local query = token:sub(9)
      if query ~= "" then
        seen_search[token] = true
        table.insert(search_tokens, { token = token, query = query })
      end
    end
  end

  if #search_tokens == 0 then
    cb(M.build_context_blocks(text, opts))
    return { cancel = function() end }
  end

  local blocks = M.build_context_blocks(text, vim.tbl_extend("force", opts, { skip_search = true }))
  local rag = require("chatollama.context.rag")
  local root = policy.get_workspace_root(opts)
  local cancelled = false
  local active_handle = nil

  local function run_next(idx)
    if cancelled then
      return
    end
    if idx > #search_tokens then
      cb(blocks)
      return
    end
    local item = search_tokens[idx]
    active_handle = rag.search(item.query, { workspace_root = root, on_transition = opts.on_transition }, function(res)
      if cancelled then
        return
      end
      table.insert(blocks, {
        label = item.token,
        content = res.content or string.format("No matches for '%s'", item.query),
      })
      run_next(idx + 1)
    end)
  end

  run_next(1)

  return {
    cancel = function()
      cancelled = true
      if active_handle and active_handle.cancel then
        active_handle.cancel()
      end
    end,
  }
end

---@param text? string
---@param opts? { bufnr?: integer, workspace_root?: string }
---@return string?, string?
function M.resolve_refs(text, opts)
  if not text or text == "" then
    return text, text
  end
  local blocks = M.build_context_blocks(text, opts)
  if #blocks == 0 then
    return text, text
  end
  local formatted = {}
  for _, b in ipairs(blocks) do
    table.insert(formatted, string.format("# %s\n%s", b.label, b.content))
  end
  return table.concat(formatted, "\n\n") .. "\n\n---\n\n" .. text, text
end

return M

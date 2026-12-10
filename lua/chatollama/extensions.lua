local M = {}

local CORE_SUBCOMMANDS = {
  chat = true,
  agent = true,
  edit = true,
  run = true,
  prompt = true,
  preset = true,
  models = true,
  status = true,
  stop = true,
  basket = true,
  pm = true,
  persona = true,
  session = true,
  rag = true,
}

---@class ChatOllamaExtensionSpec
---@field name string
---@field prompts_dir? string
---@field personas? table<string, { title?: string, system_prompt: string, mode?: "chat"|"agent" }>
---@field context_sources? table<string, fun(arg: string, ctx: table): { label: string, content: string }[]>
---@field subcommands? table<string, { run: fun(args: string[], opts: table), complete?: fun(arglead: string, parts: string[]): string[] }>
---@field on_health? fun()

---@type table<string, ChatOllamaExtensionSpec>
local registry = {}

---@type table<string, { ext: string, spec: table }>
local subcommand_index = {}

---@type table<string, { ext: string, id: string, title: string, system_prompt: string, mode: "chat"|"agent" }>
local persona_index = {}

---@type table<string, { ext: string, fn: fun(arg: string, ctx: table): table[] }>
local context_index = {}

local function rebuild_indexes()
  subcommand_index = {}
  persona_index = {}
  context_index = {}

  local names = M.list()
  for _, name in ipairs(names) do
    local spec = registry[name]
    if type(spec.subcommands) == "table" then
      for cmd_name, handler in pairs(spec.subcommands) do
        if type(cmd_name) == "string" and not CORE_SUBCOMMANDS[cmd_name] and type(handler) == "table" then
          if type(handler.run) == "function" then
            subcommand_index[cmd_name] = { ext = name, spec = handler }
          end
        end
      end
    end

    if type(spec.personas) == "table" then
      for pid, p in pairs(spec.personas) do
        if type(pid) == "string" and type(p) == "table" and type(p.system_prompt) == "string" then
          persona_index[pid] = {
            ext = name,
            id = pid,
            title = p.title or pid,
            system_prompt = p.system_prompt,
            mode = (p.mode == "agent") and "agent" or "chat",
          }
        end
      end
    end

    if type(spec.context_sources) == "table" then
      for token, fn in pairs(spec.context_sources) do
        if type(token) == "string" and vim.startswith(token, "@") and type(fn) == "function" then
          context_index[token] = { ext = name, fn = fn }
        end
      end
    end
  end
end

---@param spec ChatOllamaExtensionSpec
---@return boolean, string?
function M.register(spec)
  if type(spec) ~= "table" or type(spec.name) ~= "string" or vim.trim(spec.name) == "" then
    return false, "Extension spec must provide a non-empty 'name'"
  end

  if type(spec.subcommands) == "table" then
    for cmd_name, _ in pairs(spec.subcommands) do
      if CORE_SUBCOMMANDS[cmd_name] then
        return false, string.format("Extension '%s' cannot override core subcommand '%s'", spec.name, cmd_name)
      end
    end
  end

  registry[spec.name] = vim.deepcopy(spec)
  rebuild_indexes()

  if type(spec.prompts_dir) == "string" and spec.prompts_dir ~= "" then
    local store = package.loaded["chatollama.prompts.store"]
    if store and type(store.reload) == "function" then
      store.reload()
    end
  end

  return true, nil
end

---@param name string
---@return boolean
function M.unregister(name)
  if not registry[name] then
    return false
  end
  local had_prompts = type(registry[name].prompts_dir) == "string"
  registry[name] = nil
  rebuild_indexes()
  if had_prompts then
    local store = package.loaded["chatollama.prompts.store"]
    if store and type(store.reload) == "function" then
      store.reload()
    end
  end
  return true
end

function M.reset()
  registry = {}
  subcommand_index = {}
  persona_index = {}
  context_index = {}
end

---@param name string
---@return ChatOllamaExtensionSpec?
function M.get(name)
  return registry[name]
end

---@return string[]
function M.list()
  local names = {}
  for name in pairs(registry) do
    table.insert(names, name)
  end
  table.sort(names)
  return names
end

---@return string[]
function M.get_prompt_dirs()
  local dirs = {}
  for _, name in ipairs(M.list()) do
    local dir = registry[name].prompts_dir
    if type(dir) == "string" and dir ~= "" then
      table.insert(dirs, dir)
    end
  end
  return dirs
end

---@param id string
---@return table?
function M.get_persona(id)
  return persona_index[id]
end

---@return table[]
function M.list_personas()
  local items = {}
  for _, item in pairs(persona_index) do
    table.insert(items, item)
  end
  table.sort(items, function(a, b)
    return a.id < b.id
  end)
  return items
end

---@param name string
---@return table?
function M.get_subcommand(name)
  local entry = subcommand_index[name]
  return entry and entry.spec or nil
end

---@return string[]
function M.list_subcommands()
  local cmds = {}
  for cmd in pairs(subcommand_index) do
    table.insert(cmds, cmd)
  end
  table.sort(cmds)
  return cmds
end

---@return string[]
function M.list_context_tokens()
  local tokens = {}
  for tok in pairs(context_index) do
    table.insert(tokens, tok)
  end
  table.sort(tokens)
  return tokens
end

---@param token string
---@param ctx? table
---@return { label: string, content: string }[]?
function M.resolve_context_token(token, ctx)
  if type(token) ~= "string" or not vim.startswith(token, "@") then
    return nil
  end

  local exact = context_index[token]
  if exact then
    local ok, blocks = pcall(exact.fn, "", ctx or {})
    if ok and type(blocks) == "table" then
      return blocks
    end
    return nil
  end

  local prefix, arg = token:match("^(@[^:]+):(.*)$")
  if prefix and context_index[prefix] then
    local ok, blocks = pcall(context_index[prefix].fn, arg or "", ctx or {})
    if ok and type(blocks) == "table" then
      return blocks
    end
  end

  return nil
end

function M.run_health()
  for _, name in ipairs(M.list()) do
    local spec = registry[name]
    if type(spec.on_health) == "function" then
      local ok, err = pcall(spec.on_health)
      if not ok then
        vim.health.warn(string.format("Extension '%s' healthcheck error: %s", name, tostring(err)))
      end
    end
  end
end

return M

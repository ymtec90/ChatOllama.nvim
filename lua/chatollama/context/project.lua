local Config = require("chatollama.config")

local M = {}

-- Manifest files to detect project type
local MANIFEST_FILES = {
  ["package.json"] = "javascript",
  ["Cargo.toml"] = "rust",
  ["go.mod"] = "go",
  ["pyproject.toml"] = "python",
  ["setup.py"] = "python",
  ["requirements.txt"] = "python",
  ["Gemfile"] = "ruby",
  ["composer.json"] = "php",
  ["pom.xml"] = "java",
  ["build.gradle"] = "java",
  ["CMakeLists.txt"] = "cpp",
  ["Makefile"] = "make",
}

-- Default context files to search for
local DEFAULT_CONTEXT_FILES = {
  ".ChatOllama.md",
  "AGENTS.md",
  ".cursorrules",
  ".github/copilot-instructions.md",
}

---@param path string
---@return string?
local function read_file(path)
  local f = io.open(path, "r")
  if not f then
    return nil
  end
  local content = f:read("*all")
  f:close()
  return content
end

---@param path string
---@return boolean
local function file_exists(path)
  local f = io.open(path, "r")
  if f then
    f:close()
    return true
  end
  return false
end

---@return string
local function find_project_root()
  local cwd = vim.fn.getcwd()
  local git_dir = vim.fn.finddir(".git", cwd .. ";")
  if git_dir ~= "" then
    return vim.fn.fnamemodify(git_dir, ":h")
  end
  return cwd
end

---@return { file: string, language: string }[], string
function M.detect_project_type()
  local root = find_project_root()
  local detected = {}

  for manifest, lang in pairs(MANIFEST_FILES) do
    local path = root .. "/" .. manifest
    if file_exists(path) then
      table.insert(detected, { file = manifest, language = lang })
    end
  end

  return detected, root
end

---@return string?
function M.generate_summary()
  local detected, root = M.detect_project_type()
  if #detected == 0 then
    return nil
  end

  local languages = {}
  local details = {}

  for _, d in ipairs(detected) do
    if not vim.tbl_contains(languages, d.language) then
      table.insert(languages, d.language)
    end

    if d.file == "package.json" then
      local content = read_file(root .. "/package.json")
      if content then
        local ok, json = pcall(vim.json.decode, content)
        if ok and type(json) == "table" then
          if type(json.dependencies) == "table" then
            if json.dependencies.react then
              table.insert(details, "React")
            end
            if json.dependencies.vue then
              table.insert(details, "Vue")
            end
            if json.dependencies.svelte then
              table.insert(details, "Svelte")
            end
            if json.dependencies.express then
              table.insert(details, "Express")
            end
            if json.dependencies.next then
              table.insert(details, "Next.js")
            end
          end
          if type(json.devDependencies) == "table" then
            if json.devDependencies.typescript then
              for i, l in ipairs(languages) do
                if l == "javascript" then
                  languages[i] = "typescript"
                end
              end
            end
            if json.devDependencies.tailwindcss then
              table.insert(details, "Tailwind")
            end
            if json.devDependencies.vite then
              table.insert(details, "Vite")
            end
          end
        end
      end
    end

    if d.file == "Cargo.toml" then
      local content = read_file(root .. "/Cargo.toml")
      if content then
        if content:match("%[dependencies%][^%[]*tokio") then
          table.insert(details, "Tokio")
        end
        if content:match("%[dependencies%][^%[]*actix") then
          table.insert(details, "Actix")
        end
      end
    end
  end

  local lang_str = table.concat(languages, "/")
  local summary = lang_str:sub(1, 1):upper() .. lang_str:sub(2) .. " project"

  if #details > 0 then
    summary = summary .. " using " .. table.concat(details, ", ")
  end

  return summary
end

---@return { name: string, content: string }?
function M.find_context_file()
  local root = find_project_root()
  local context_files = Config.options
      and Config.options.context
      and Config.options.context.project
      and Config.options.context.project.context_files
    or DEFAULT_CONTEXT_FILES

  for _, filename in ipairs(context_files) do
    local path = root .. "/" .. filename
    if file_exists(path) then
      local content = read_file(path)
      if content then
        return {
          name = filename,
          content = content,
        }
      end
    end
  end

  return nil
end

---@return { type: "project", name: string, content: string }?
function M.get_context()
  local context_file = M.find_context_file()

  if not context_file then
    vim.notify("No project context file found", vim.log.levels.WARN)
    return nil
  end

  return {
    type = "project",
    name = context_file.name,
    content = context_file.content,
  }
end

return M

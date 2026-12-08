local new_set = MiniTest.new_set
local expect = MiniTest.expect

local orig_getcwd
local orig_finddir
local orig_fnamemodify
local orig_notify
local orig_io_open
local orig_pkg_config
local orig_pkg_project
local project

local T = new_set({
  hooks = {
    pre_case = function()
      orig_getcwd = vim.fn.getcwd
      orig_finddir = vim.fn.finddir
      orig_fnamemodify = vim.fn.fnamemodify
      orig_notify = vim.notify
      orig_io_open = io.open
      orig_pkg_config = package.loaded["chatollama.config"]
      orig_pkg_project = package.loaded["chatollama.context.project"]

      package.loaded["chatollama.config"] = {
        options = {
          context = {
            project = {
              context_files = { ".ChatOllama.md", "custom.md" },
            },
          },
        },
      }
      package.loaded["chatollama.context.project"] = nil

      ---@diagnostic disable-next-line: duplicate-set-field
      vim.fn.getcwd = function()
        return "/fake/cwd"
      end
      ---@diagnostic disable-next-line: duplicate-set-field
      vim.fn.finddir = function(name, path)
        if name == ".git" and path:match("/fake/cwd/project") then
          return "/fake/cwd/project/.git"
        end
        return ""
      end
      ---@diagnostic disable-next-line: duplicate-set-field
      vim.fn.fnamemodify = function(path, mods)
        if mods == ":h" then
          return path:gsub("/%.git$", "")
        end
        return path
      end
      ---@diagnostic disable-next-line: duplicate-set-field
      vim.notify = function() end

      project = require("chatollama.context.project")
    end,
    post_case = function()
      vim.fn.getcwd = orig_getcwd
      vim.fn.finddir = orig_finddir
      vim.fn.fnamemodify = orig_fnamemodify
      vim.notify = orig_notify
      rawset(io, "open", orig_io_open)
      package.loaded["chatollama.config"] = orig_pkg_config
      package.loaded["chatollama.context.project"] = orig_pkg_project
    end,
  },
})

T["detect_project_type"] = new_set()

T["detect_project_type"]["falls back to cwd if .git not found"] = function()
  rawset(io, "open", function()
    return nil
  end)
  local detected, root = project.detect_project_type()
  expect.equality(detected, {})
  expect.equality(root, "/fake/cwd")
end

T["detect_project_type"]["uses .git parent directory as root"] = function()
  ---@diagnostic disable-next-line: duplicate-set-field
  vim.fn.getcwd = function()
    return "/fake/cwd/project/src"
  end
  rawset(io, "open", function()
    return nil
  end)
  local detected, root = project.detect_project_type()
  expect.equality(detected, {})
  expect.equality(root, "/fake/cwd/project")
end

T["detect_project_type"]["detects single manifest file"] = function()
  rawset(io, "open", function(path)
    if path:match("package%.json$") then
      return {
        close = function() end,
        read = function()
          return "{}"
        end,
      }
    end
    return nil
  end)
  local detected = project.detect_project_type()
  expect.equality(#detected, 1)
  expect.equality(detected[1].file, "package.json")
  expect.equality(detected[1].language, "javascript")
end

T["generate_summary"] = new_set()

T["generate_summary"]["returns nil if no manifests detected"] = function()
  rawset(io, "open", function()
    return nil
  end)
  expect.equality(project.generate_summary(), nil)
end

T["generate_summary"]["extracts details from package.json"] = function()
  rawset(io, "open", function(path)
    if path:match("package%.json$") then
      return {
        close = function() end,
        read = function()
          return vim.json.encode({
            dependencies = { react = "^18.0.0", express = "^4.17.1", next = "^12.0.0" },
            devDependencies = { typescript = "^4.5.4", tailwindcss = "^3.0.0", vite = "^2.0.0" },
          })
        end,
      }
    end
    return nil
  end)

  local summary = project.generate_summary()
  expect.equality(summary:match("Typescript") ~= nil, true)
  expect.equality(summary:match("React") ~= nil, true)
  expect.equality(summary:match("Express") ~= nil, true)
  expect.equality(summary:match("Next%.js") ~= nil, true)
  expect.equality(summary:match("Tailwind") ~= nil, true)
  expect.equality(summary:match("Vite") ~= nil, true)
end

T["generate_summary"]["extracts details from Cargo.toml"] = function()
  rawset(io, "open", function(path)
    if path:match("Cargo%.toml$") then
      return {
        close = function() end,
        read = function()
          return '[dependencies]\ntokio = "1.0"\nactix = "2.0"'
        end,
      }
    end
    return nil
  end)

  local summary = project.generate_summary()
  expect.equality(summary:match("Rust project") ~= nil, true)
  expect.equality(summary:match("Tokio") ~= nil, true)
  expect.equality(summary:match("Actix") ~= nil, true)
end

T["context_files"] = new_set()

T["context_files"]["find_context_file returns nil if not found"] = function()
  rawset(io, "open", function()
    return nil
  end)
  expect.equality(project.find_context_file(), nil)
end

T["context_files"]["find_context_file returns content if found"] = function()
  rawset(io, "open", function(path)
    if path:match("%.ChatOllama%.md$") then
      return {
        close = function() end,
        read = function()
          return "context content"
        end,
      }
    end
    return nil
  end)

  local ctx = project.find_context_file()
  expect.no_equality(ctx, nil)
  expect.equality(ctx.name, ".ChatOllama.md")
  expect.equality(ctx.content, "context content")
end

T["context_files"]["get_context returns formatted context item"] = function()
  rawset(io, "open", function(path)
    if path:match("%.ChatOllama%.md$") then
      return {
        close = function() end,
        read = function()
          return "context content"
        end,
      }
    end
    return nil
  end)

  local ctx = project.get_context()
  expect.no_equality(ctx, nil)
  expect.equality(ctx.type, "project")
  expect.equality(ctx.name, ".ChatOllama.md")
  expect.equality(ctx.content, "context content")
end

T["context_files"]["get_context returns nil and notifies if no file"] = function()
  rawset(io, "open", function()
    return nil
  end)
  local notified = false
  ---@diagnostic disable-next-line: duplicate-set-field
  vim.notify = function()
    notified = true
  end

  local ctx = project.get_context()
  expect.equality(ctx, nil)
  expect.equality(notified, true)
end

return T

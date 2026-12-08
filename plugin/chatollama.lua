vim.api.nvim_create_user_command("ChatOllama", function(opts)
  require("chatollama.commands").dispatch(opts)
end, {
  nargs = "*",
  range = true,
  complete = function(arglead, cmdline)
    return require("chatollama.commands").complete(arglead, cmdline)
  end,
})

-- Temporary v1 command shims (removed in v2.1)
vim.api.nvim_create_user_command("ChatOllamaActAs", function()
  vim.deprecate(":ChatOllamaActAs", ":ChatOllama prompt list", "2.1.0", "ChatOllama.nvim", false)
  require("chatollama.commands").dispatch({ fargs = { "prompt", "list" } })
end, {})

vim.api.nvim_create_user_command("ChatOllamaEditWithInstructions", function(opts)
  vim.deprecate(":ChatOllamaEditWithInstructions", ":ChatOllama edit", "2.1.0", "ChatOllama.nvim", false)
  require("chatollama.commands").dispatch(vim.tbl_extend("force", opts, { fargs = { "edit" } }))
end, {
  range = true,
})

vim.api.nvim_create_user_command("ChatOllamaRun", function(opts)
  vim.deprecate(":ChatOllamaRun", ":ChatOllama run <id>", "2.1.0", "ChatOllama.nvim", false)
  require("chatollama.commands").dispatch(vim.tbl_extend("force", opts, {
    fargs = vim.list_extend({ "run" }, opts.fargs or {}),
  }))
end, {
  nargs = "*",
  range = true,
  complete = function(arglead)
    local ids = {}
    for _, tpl in ipairs(require("chatollama.prompts").list()) do
      if vim.startswith(tpl.id, arglead) then
        table.insert(ids, tpl.id)
      end
    end
    return ids
  end,
})

vim.api.nvim_create_user_command("ChatOllamaCompleteCode", function(opts)
  vim.deprecate(":ChatOllamaCompleteCode", ":ChatOllama run complete_code", "2.1.0", "ChatOllama.nvim", false)
  require("chatollama.commands").dispatch(vim.tbl_extend("force", opts, {
    fargs = { "run", "complete_code" },
  }))
end, {
  range = true,
})

vim.api.nvim_create_user_command("ChatOllama", function(opts)
  require("chatollama.commands").dispatch(opts)
end, {
  nargs = "*",
  range = true,
  complete = function(arglead, cmdline)
    return require("chatollama.commands").complete(arglead, cmdline)
  end,
})

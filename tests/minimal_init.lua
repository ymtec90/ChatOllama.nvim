local root = vim.fn.getcwd()
vim.opt.rtp:prepend(root)

local test_data_dir = root .. "/.tests/chatollama_data"
vim.fn.mkdir(test_data_dir, "p")
vim.env.CHATOLLAMA_DATA_DIR = test_data_dir

local mini_path = vim.env.MINI_NVIM_PATH or (root .. "/.tests/mini.nvim")

if vim.fn.isdirectory(mini_path) == 0 then
  vim.fn.mkdir(vim.fn.fnamemodify(mini_path, ":h"), "p")
  local res = vim
    .system({
      "git",
      "clone",
      "--filter=blob:none",
      "--depth=1",
      "https://github.com/echasnovski/mini.nvim",
      mini_path,
    }, { text = true })
    :wait()
  if res.code ~= 0 then
    error(("Failed to clone mini.nvim (%d): %s"):format(res.code, res.stderr or ""))
  end
end

vim.opt.rtp:prepend(mini_path)
require("mini.test").setup()

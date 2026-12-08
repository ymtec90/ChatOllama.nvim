local frontmatter = require("chatollama.prompts.frontmatter")
local store = require("chatollama.prompts.store")
local editor = require("chatollama.prompts.editor")

local M = {}

M.frontmatter = frontmatter
M.store = store
M.editor = editor

M.reload = store.reload
M.list = store.list
M.get = store.get
M.render = store.render
M.setup_hot_reload = store.setup_hot_reload
M.dispatch = editor.dispatch

return M

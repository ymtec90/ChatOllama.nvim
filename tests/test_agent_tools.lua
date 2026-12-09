local new_set = MiniTest.new_set
local expect = MiniTest.expect

local Config = require("chatollama.config")
local tools = require("chatollama.agent.tools")
local system_mock = require("tests.helpers.system_mock")

local tmp_dirs = {}
local created_bufs = {}

local function make_workspace(files)
  local root = vim.fn.tempname()
  vim.fn.mkdir(root, "p")
  table.insert(tmp_dirs, root)
  for rel, content in pairs(files or {}) do
    local full = root .. "/" .. rel
    vim.fn.mkdir(vim.fn.fnamemodify(full, ":h"), "p")
    local fd = assert(io.open(full, "w"), "unable to write workspace file")
    fd:write(content)
    fd:close()
  end
  return root
end

local T = new_set({
  hooks = {
    pre_case = function()
      Config.setup({ preset = "edge_8gb" })
    end,
    post_case = function()
      system_mock.restore()
      for _, b in ipairs(created_bufs) do
        if vim.api.nvim_buf_is_valid(b) then
          vim.api.nvim_buf_delete(b, { force = true })
        end
      end
      created_bufs = {}
      for _, d in ipairs(tmp_dirs) do
        vim.fn.delete(d, "rf")
      end
      tmp_dirs = {}
    end,
  },
})

T["registry exposes strictly the 6 closed MVP tools"] = function()
  local list = tools.list()
  expect.equality(list, {
    "read_file",
    "search_grep",
    "list_files",
    "diagnostics_lsp",
    "edit_buffer_diff",
    "run_shell",
  })
  expect.equality(#tools.schemas(), 6)
end

T["read_file caps at 150 lines or 6 KB and blocks traversal"] = function()
  local lines_200 = {}
  for i = 1, 200 do
    table.insert(lines_200, string.format("line_%03d", i))
  end

  local root = make_workspace({
    ["many.txt"] = table.concat(lines_200, "\n"),
    ["big.txt"] = string.rep("x", 8000),
  })

  local res_lines = nil
  tools.execute(
    "read_file",
    { path = "many.txt", start_line = 1, end_line = 200 },
    { workspace_root = root },
    function(r)
      res_lines = r
    end
  )
  assert(res_lines, "expected read_file result")
  expect.equality(res_lines.ok, true)
  expect.equality(res_lines.end_line, 150)
  expect.equality(res_lines.truncated, true)
  expect.equality(res_lines.next_start_line, 151)

  local res_bytes = nil
  tools.execute("read_file", { path = "big.txt" }, { workspace_root = root }, function(r)
    res_bytes = r
  end)
  assert(res_bytes, "expected read_file byte-capped result")
  expect.equality(res_bytes.ok, true)
  expect.equality(#res_bytes.content <= 6144, true)
  expect.equality(res_bytes.truncated, true)

  local res_trav = nil
  tools.execute("read_file", { path = "../secret" }, { workspace_root = root }, function(r)
    res_trav = r
  end)
  assert(res_trav, "expected traversal rejection")
  expect.equality(res_trav.ok, false)
  expect.equality(res_trav.blocked, true)
end

T["search_grep caps matches at 30 using vim.system mock"] = function()
  local root = make_workspace({ ["a.lua"] = "local x = 1\n" })
  local fake_matches = {}
  for i = 1, 45 do
    table.insert(fake_matches, string.format("a.lua:%d:1:match_%d", i, i))
  end

  system_mock.install(function()
    return { code = 0, stdout = table.concat(fake_matches, "\n") }
  end)

  ---@type table?
  local got = nil
  tools.execute(
    "search_grep",
    { pattern = "match", glob = "*.lua" },
    { workspace_root = root, use_rg = true },
    function(r)
      got = r
    end
  )

  vim.wait(500, function()
    return got ~= nil
  end, 10)
  assert(got, "expected search_grep result")
  expect.equality(got.ok, true)
  expect.equality(got.count, 30)
  expect.equality(got.truncated, true)
end

T["list_files skips .git/node_modules, clamps depth <= 3, and caps at 80 entries"] = function()
  local files = {
    [".git/HEAD"] = "ref: refs/heads/main",
    ["node_modules/pkg/index.js"] = "module.exports = {}",
    ["d1/d2/d3/d4/too_deep.txt"] = "hidden at depth 5",
  }
  for i = 1, 90 do
    files[string.format("file_%03d.lua", i)] = "return true"
  end
  local root = make_workspace(files)

  local res_shallow = nil
  tools.execute("list_files", { depth = 99 }, { workspace_root = root }, function(r)
    res_shallow = r
  end)
  assert(res_shallow, "expected list_files result")
  expect.equality(res_shallow.ok, true)
  expect.equality(res_shallow.depth, 3)
  expect.equality(res_shallow.count, 80)
  expect.equality(res_shallow.truncated, true)

  local joined = table.concat(res_shallow.entries, "\n")
  expect.equality(joined:match("%.git") == nil, true)
  expect.equality(joined:match("node_modules") == nil, true)
  expect.equality(joined:match("too_deep%.txt") == nil, true)
end

T["diagnostics_lsp reads vim.diagnostic.get and caps at 25"] = function()
  local root = make_workspace({ ["diag.lua"] = "local x = 1\n" })
  local bufnr = vim.fn.bufadd(root .. "/diag.lua")
  table.insert(created_bufs, bufnr)
  vim.fn.bufload(bufnr)

  local ns = vim.api.nvim_create_namespace("TestAgentToolDiag")
  local diags = {}
  for i = 1, 30 do
    table.insert(diags, {
      lnum = 0,
      col = 0,
      severity = vim.diagnostic.severity.ERROR,
      message = string.format("err %d", i),
    })
  end
  vim.diagnostic.set(ns, bufnr, diags)

  local res = nil
  tools.execute("diagnostics_lsp", { path = "diag.lua", severity = "error" }, { workspace_root = root }, function(r)
    res = r
  end)
  assert(res, "expected diagnostics_lsp result")
  expect.equality(res.ok, true)
  expect.equality(res.total, 30)
  expect.equality(#res.items, 25)
  expect.equality(res.truncated, true)
end

T["edit_buffer_diff previews with ui.diff, rejects cleanly, and preserves undo on accept"] = function()
  local root = make_workspace({ ["edit_me.lua"] = "local a = 1\nlocal b = 2\n" })
  local target_path = root .. "/edit_me.lua"
  local bufnr = vim.fn.bufadd(target_path)
  table.insert(created_bufs, bufnr)
  vim.fn.bufload(bufnr)
  vim.api.nvim_set_current_buf(bufnr)
  vim.o.undolevels = vim.o.undolevels

  -- Reject flow leaves buffer untouched
  local reject_res = nil
  tools.execute("edit_buffer_diff", {
    path = "edit_me.lua",
    hunks = { { search = "local a = 1", replace = "local a = 99" } },
  }, {
    workspace_root = root,
    on_diff_session = function(session)
      session.reject()
    end,
  }, function(r)
    reject_res = r
  end)
  assert(reject_res, "expected reject diff result")
  expect.equality(reject_res.ok, true)
  expect.equality(reject_res.approved, false)
  expect.equality(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), { "local a = 1", "local b = 2" })

  -- Hidden buffer opens a visible window when no custom open_diff override is set
  local hidden_path = root .. "/hidden.lua"
  local hfd = assert(io.open(hidden_path, "w"), "unable to write hidden.lua")
  hfd:write("local h = 1\n")
  hfd:close()
  local hidden_res = nil
  local hidden_win_opened = false
  tools.execute("edit_buffer_diff", {
    path = "hidden.lua",
    hunks = { { search = "local h = 1", replace = "local h = 2" } },
  }, {
    workspace_root = root,
    on_diff_session = function(session)
      local hbuf = vim.fn.bufnr(vim.uv.fs_realpath(hidden_path) or hidden_path, false)
      if hbuf ~= -1 then
        table.insert(created_bufs, hbuf)
        hidden_win_opened = vim.fn.bufwinid(hbuf) ~= -1
      end
      session.reject()
    end,
  }, function(r)
    hidden_res = r
  end)
  assert(hidden_res, "expected hidden buffer diff result")
  expect.equality(hidden_win_opened, true)
  local hbuf_after = vim.fn.bufnr(vim.uv.fs_realpath(hidden_path) or hidden_path, false)
  local hwin = hbuf_after ~= -1 and vim.fn.bufwinid(hbuf_after) or -1
  if hwin ~= -1 and #vim.api.nvim_list_wins() > 1 then
    vim.api.nvim_win_close(hwin, true)
  end
  vim.api.nvim_set_current_buf(bufnr)

  -- Accept flow applies via nvim_buf_set_lines and preserves native undo ('u')
  local accept_res = nil
  tools.execute("edit_buffer_diff", {
    path = "edit_me.lua",
    hunks = { { search = "local a = 1", replace = "local a = 42" } },
  }, {
    workspace_root = root,
    on_diff_session = function(session)
      session.accept_all()
    end,
  }, function(r)
    accept_res = r
  end)
  assert(accept_res, "expected accept diff result")
  expect.equality(accept_res.ok, true)
  expect.equality(accept_res.approved, true)
  expect.equality(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), { "local a = 42", "local b = 2" })

  vim.cmd("silent undo")
  expect.equality(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), { "local a = 1", "local b = 2" })
end

T["run_shell blocks denylist, requires confirm outside allowlist, and truncates > 4 KB output"] = function()
  local root = make_workspace({})

  local blocked_res = nil
  tools.execute("run_shell", { command = "rm -rf /tmp/foo" }, { workspace_root = root }, function(r)
    blocked_res = r
  end)
  assert(blocked_res, "expected denylist result")
  expect.equality(blocked_res.ok, false)
  expect.equality(blocked_res.blocked, true)

  local denied_res = nil
  tools.execute("run_shell", { command = "echo should_not_run" }, {
    workspace_root = root,
    confirm_shell = function(_cmd, _cwd, cb)
      cb(false)
    end,
  }, function(r)
    denied_res = r
  end)
  assert(denied_res, "expected user denial result")
  expect.equality(denied_res.approved, false)
  expect.equality(denied_res.rejected, true)

  -- Allowlisted command executes directly without confirm prompt & truncates output > 4 KB
  local long_out = string.rep("A", 3000) .. string.rep("Z", 3000)
  system_mock.install(function()
    return { code = 0, stdout = long_out }
  end)

  ---@type table?
  local shell_res = nil
  tools.execute("run_shell", { command = "git status" }, {
    workspace_root = root,
    confirm_shell = function()
      error("allowlisted command should not prompt for confirmation")
    end,
  }, function(r)
    shell_res = r
  end)

  vim.wait(500, function()
    return shell_res ~= nil
  end, 10)
  assert(shell_res, "expected shell execution result")
  expect.equality(shell_res.ok, true)
  expect.equality(shell_res.truncated, true)
  expect.equality(#shell_res.content <= 4096, true)
end

return T

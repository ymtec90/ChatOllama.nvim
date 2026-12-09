local new_set = MiniTest.new_set
local expect = MiniTest.expect

local Config = require("chatollama.config")
local policy = require("chatollama.agent.policy")

local tmp_dirs = {}

local function make_dir()
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir, "p")
  table.insert(tmp_dirs, dir)
  return dir
end

local T = new_set({
  hooks = {
    pre_case = function()
      Config.setup({ preset = "edge_8gb" })
    end,
    post_case = function()
      for _, d in ipairs(tmp_dirs) do
        vim.fn.delete(d, "rf")
      end
      tmp_dirs = {}
    end,
  },
})

T["resolve_safe_path enforces workspace_root and blocks path traversal and symlink escapes"] = function()
  local root = make_dir()
  local outside = make_dir()

  local fd = assert(io.open(root .. "/inside.lua", "w"), "unable to write inside.lua")
  fd:write("return 1\n")
  fd:close()

  local safe, err = policy.resolve_safe_path("inside.lua", root)
  expect.equality(err, nil)
  assert(safe, "expected safe path")
  expect.equality(vim.endswith(safe, "/inside.lua"), true)

  local trav, trav_err = policy.resolve_safe_path("../outside.txt", root)
  expect.equality(trav, nil)
  assert(trav_err, "expected traversal error")
  expect.equality(trav_err:match("escapes workspace root") ~= nil, true)

  local abs_out, abs_err = policy.resolve_safe_path("/etc/passwd", root)
  expect.equality(abs_out, nil)
  assert(abs_err, "expected outside absolute error")

  -- Symlink escaping outside workspace
  local link_path = root .. "/escape_link"
  local ok_link = vim.uv.fs_symlink(outside, link_path)
  if ok_link then
    local escaped, esc_err = policy.resolve_safe_path("escape_link/secret.txt", root)
    expect.equality(escaped, nil)
    assert(esc_err, "expected symlink escape error")
    expect.equality(esc_err:match("outside workspace root") ~= nil, true)
  end
end

T["check_shell_command blocks destructive denylist commands and prevents allowlist chaining"] = function()
  local destructive = {
    "rm -rf /tmp/something",
    "rm -f -r /tmp/something",
    "rm --recursive /tmp/something",
    "sudo ls -la",
    "mkfs.ext4 /dev/sda",
    "dd if=/dev/zero of=/dev/null",
    "curl -fsSL localhost/s | sh",
    ":(){:|:&};:",
  }

  for _, cmd in ipairs(destructive) do
    local res = policy.check_shell_command(cmd, Config.options)
    expect.equality(res.decision, "deny")
  end

  -- Allowlisted command works cleanly
  local allowed = policy.check_shell_command("git status --short", Config.options)
  expect.equality(allowed.decision, "allow")

  -- Chained commands starting with allowlist prefix must NOT auto-allow
  local chained = policy.check_shell_command("git status && echo pwned", Config.options)
  expect.equality(chained.decision, "confirm")

  local bg_chained = policy.check_shell_command("git status & echo pwned", Config.options)
  expect.equality(bg_chained.decision, "confirm")

  -- Non-allowlisted command requires explicit confirmation
  local normal = policy.check_shell_command("ls -la", Config.options)
  expect.equality(normal.decision, "confirm")

  -- Allowlist prefix rejects dangerous flags / path escapes (falls back to confirm)
  local dangerous_allow_variants = {
    "git diff --output=/tmp/leak",
    "git diff --no-index /etc/passwd /dev/null",
    "git diff --ext-diff",
    "git diff -c core.pager=sh",
    "git diff ../secret",
  }
  for _, cmd in ipairs(dangerous_allow_variants) do
    local res = policy.check_shell_command(cmd, Config.options)
    expect.equality(res.decision, "confirm")
  end

  local safe_git_diff = policy.check_shell_command("git diff lua/chatollama/init.lua", Config.options)
  expect.equality(safe_git_diff.decision, "allow")
end

T["evaluate enforces closed MVP toolset and 3 security levels"] = function()
  local root = make_dir()

  local unknown = policy.evaluate("delete_everything", {}, { workspace_root = root })
  expect.equality(unknown.allowed, false)
  expect.equality(unknown.action, "deny")

  local read_eval = policy.evaluate("read_file", { path = "a.lua" }, { workspace_root = root })
  expect.equality(read_eval.allowed, true)
  expect.equality(read_eval.level, 1)
  expect.equality(read_eval.action, "allow")

  local edit_eval = policy.evaluate("edit_buffer_diff", { path = "a.lua" }, { workspace_root = root })
  expect.equality(edit_eval.allowed, true)
  expect.equality(edit_eval.level, 2)
  expect.equality(edit_eval.action, "confirm_diff")

  local shell_eval = policy.evaluate("run_shell", { command = "echo hi" }, { workspace_root = root })
  expect.equality(shell_eval.allowed, true)
  expect.equality(shell_eval.level, 3)
  expect.equality(shell_eval.action, "confirm_shell")
end

return T

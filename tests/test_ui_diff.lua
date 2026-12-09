local new_set = MiniTest.new_set
local expect = MiniTest.expect

local diff = require("chatollama.ui.diff")

local created_bufs = {}

local function make_editable_buffer(lines)
  local bufnr = vim.api.nvim_create_buf(true, false)
  table.insert(created_bufs, bufnr)
  vim.api.nvim_set_current_buf(bufnr)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, lines)
  -- Create an undo break so subsequent nvim_buf_set_lines can be undone atomically
  vim.o.undolevels = vim.o.undolevels
  return bufnr
end

local T = new_set({
  hooks = {
    post_case = function()
      for _, b in ipairs(created_bufs) do
        if vim.api.nvim_buf_is_valid(b) then
          vim.api.nvim_buf_delete(b, { force = true })
        end
      end
      created_bufs = {}
    end,
  },
})

T["compute_hunks detects replacements, insertions, and deletions"] = function()
  local hunks = diff.compute_hunks({ "a", "b", "c" }, { "a", "x", "y", "c", "z" })
  expect.equality(#hunks, 2)
  expect.equality(hunks[1].old_lines, { "b" })
  expect.equality(hunks[1].new_lines, { "x", "y" })
  expect.equality(hunks[2].old_count, 0)
  expect.equality(hunks[2].new_lines, { "z" })
end

T["renders extmarks, navigates hunks, toggles unified view, and rejects without mutating"] = function()
  local bufnr = make_editable_buffer({ "line1", "line2", "line3", "line4" })
  local rejected = false

  local session = diff.open({
    bufnr = bufnr,
    new_lines = { "line1", "changed2", "line3", "changed4" },
    on_reject = function()
      rejected = true
    end,
  })

  assert(session, "expected diff session")
  expect.equality(session.is_open(), true)
  expect.equality(#session.get_hunks(), 2)

  local ns = vim.api.nvim_create_namespace("ChatOllamaDiffNS")
  local marks = vim.api.nvim_buf_get_extmarks(bufnr, ns, 0, -1, {})
  expect.equality(#marks > 0, true)

  expect.equality(session.next_hunk(), 2)
  expect.equality(session.prev_hunk(), 1)

  expect.equality(session.toggle_view(), true)
  expect.equality(session.toggle_view(), false)

  session.reject()
  expect.equality(rejected, true)
  expect.equality(session.is_open(), false)
  expect.equality(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), { "line1", "line2", "line3", "line4" })
  expect.equality(#vim.api.nvim_buf_get_extmarks(bufnr, ns, 0, -1, {}), 0)
end

T["accept_hunk applies hunks individually and preserves native undo"] = function()
  local bufnr = make_editable_buffer({ "a", "b", "c", "d" })
  local accepted = false

  local session = diff.open({
    bufnr = bufnr,
    new_lines = { "a", "b1", "b2", "c", "d1" },
    on_accept = function()
      accepted = true
    end,
  })
  assert(session, "expected diff session")
  expect.equality(#session.get_hunks(), 2)

  expect.equality(session.accept_hunk(1), true)
  expect.equality(session.is_open(), true)
  expect.equality(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), { "a", "b1", "b2", "c", "d" })

  expect.equality(session.accept_hunk(1), true)
  expect.equality(accepted, true)
  expect.equality(session.is_open(), false)
  expect.equality(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), { "a", "b1", "b2", "c", "d1" })
end

T["accept_all applies range atomically and vim undo restores original buffer"] = function()
  local bufnr = make_editable_buffer({ "head", "old_one", "old_two", "tail" })
  local session = diff.open({
    bufnr = bufnr,
    start_line = 2,
    end_line = 3,
    new_lines = { "new_one", "new_two", "new_three" },
  })
  assert(session, "expected diff session")

  expect.equality(session.accept_all(), true)
  expect.equality(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), {
    "head",
    "new_one",
    "new_two",
    "new_three",
    "tail",
  })

  vim.cmd("silent undo")
  expect.equality(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), {
    "head",
    "old_one",
    "old_two",
    "tail",
  })
end

T["reopening on same buffer closes previous session and restores pre-existing keymaps"] = function()
  local target_buf = make_editable_buffer({ "line1", "line2" })
  local orig_called = false
  vim.keymap.set("n", "a", function()
    orig_called = true
  end, { buffer = target_buf, silent = true, desc = "Original user map" })

  -- Switch to a different current buffer so target_buf is non-current
  local other_buf = make_editable_buffer({ "other" })
  expect.equality(vim.api.nvim_get_current_buf(), other_buf)

  local s1_rejected = false
  local s1 = diff.open({
    bufnr = target_buf,
    new_lines = { "line1", "changed1" },
    on_reject = function()
      s1_rejected = true
    end,
  })
  assert(s1, "expected first diff session")
  expect.equality(s1.is_open(), true)

  local s2 = diff.open({
    bufnr = target_buf,
    new_lines = { "line1", "changed2" },
  })
  assert(s2, "expected second diff session")
  expect.equality(s1_rejected, true)
  expect.equality(s1.is_open(), false)
  expect.equality(s2.is_open(), true)

  s2.reject()
  expect.equality(s2.is_open(), false)

  -- Switch back to target_buf and verify original 'a' keymap was restored
  vim.api.nvim_set_current_buf(target_buf)
  vim.api.nvim_feedkeys("a", "x", false)
  expect.equality(orig_called, true)
end

return T

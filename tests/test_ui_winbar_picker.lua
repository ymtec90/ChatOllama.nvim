local new_set = MiniTest.new_set
local expect = MiniTest.expect

local Config = require("chatollama.config")
local picker = require("chatollama.ui.picker")
local winbar = require("chatollama.ui.winbar")

local orig_select
local orig_input

local T = new_set({
  hooks = {
    pre_case = function()
      Config.setup({ preset = "edge_8gb" })
      orig_select = vim.ui.select
      orig_input = vim.ui.input
    end,
    post_case = function()
      vim.ui.select = orig_select
      vim.ui.input = orig_input
      package.loaded["snacks.picker"] = nil
      package.loaded["fzf-lua"] = nil
      package.loaded["fzf-lua.previewer.builtin"] = nil
      package.loaded["telescope.pickers"] = nil
      package.loaded["telescope.finders"] = nil
      package.loaded["telescope.config"] = nil
      package.loaded["telescope.actions"] = nil
      package.loaded["telescope.actions.state"] = nil
      package.loaded["telescope.previewers"] = nil
    end,
  },
})

T["winbar.format formats edge telemetry and optional transient status"] = function()
  local text = winbar.format({
    preset = "edge_8gb",
    model = "lfm3:1.7b",
    ctx_used = 1400,
    ctx_max = 4096,
    tokens_per_second = 11.4,
    ram_gb = 1.3,
  })

  expect.equality(text, "[edge_8gb] · lfm3:1.7b · ctx 1.4k/4.1k · 11.4 tok/s · RAM ~1.3 GB")

  local busy = winbar.format({
    ctx_used = 500,
    ctx_max = 4096,
    status = "unloading embed -> loading lfm3",
  })
  expect.equality(busy:match("ctx 500/4%.1k") ~= nil, true)
  expect.equality(busy:match("%[unloading embed %-> loading lfm3%]") ~= nil, true)
end

T["winbar.apply sets window winbar option and escapes percent signs"] = function()
  local winid = vim.api.nvim_get_current_win()
  local applied = winbar.apply(winid, { model = "lfm3:100%", ctx_used = 200, ctx_max = 4096 })
  assert(applied, "expected winbar to be applied")
  local raw = vim.api.nvim_get_option_value("winbar", { win = winid })
  expect.equality(raw:match("lfm3:100%%%%") ~= nil, true)

  Config.options.ui.show_winbar = false
  expect.equality(winbar.apply(winid, { model = "x" }), nil)
end

T["picker.detect_backend falls back to native and uses optional adapters when present"] = function()
  expect.equality(picker.detect_backend("auto"), "native")
  expect.equality(picker.detect_backend("native"), "native")

  local snacks_called = false
  package.loaded["snacks.picker"] = {
    select = function(items, _opts, cb)
      snacks_called = true
      cb(items[1], 1)
    end,
  }
  expect.equality(picker.detect_backend("auto"), "snacks")
  expect.equality(picker.detect_backend("native"), "native")

  local chosen = nil
  picker.select({ "a", "b" }, { prompt = "Pick:" }, function(c)
    chosen = c
  end)
  expect.equality(snacks_called, true)
  expect.equality(chosen, "a")
end

T["picker.select and picker.input delegate cleanly to vim.ui"] = function()
  local got_select = nil
  local got_input = nil

  ---@diagnostic disable-next-line: duplicate-set-field
  vim.ui.select = function(items, opts, cb)
    expect.equality(opts.prompt, "Choose:")
    cb(items[2], 2)
  end
  ---@diagnostic disable-next-line: duplicate-set-field
  vim.ui.input = function(opts, cb)
    expect.equality(opts.default, "init")
    cb("typed")
  end

  picker.select({ "x", "y" }, { prompt = "Choose:", backend = "native" }, function(c)
    got_select = c
  end)
  picker.input({ default = "init" }, function(val)
    got_input = val
  end)

  expect.equality(got_select, "y")
  expect.equality(got_input, "typed")
end

T["picker.select supports optional fzf-lua adapter with previewer"] = function()
  local fzf_exec_called = false
  local captured_preview = nil
  local tmp_preview_buf = vim.api.nvim_create_buf(false, true)

  package.loaded["fzf-lua.previewer.builtin"] = {
    base = {
      extend = function()
        local cls = {}
        function cls:get_tmp_buffer()
          return tmp_preview_buf
        end
        function cls:set_preview_buf(bufnr)
          captured_preview = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
        end
        return cls
      end,
    },
  }
  package.loaded["fzf-lua"] = {
    fzf_exec = function(labels, opts)
      fzf_exec_called = true
      expect.equality(#labels, 2)
      assert(opts.previewer, "expected fzf-lua previewer")
      opts.previewer:populate_preview_buf(labels[2])
      opts.actions["default"]({ labels[2] })
    end,
  }

  local chosen = nil
  picker.select({ { id = "one" }, { id = "two" } }, {
    prompt = "Select",
    format_item = function(item)
      return item.id
    end,
    preview_item = function(item)
      return { "preview:" .. item.id }
    end,
  }, function(item)
    chosen = item
  end)

  vim.api.nvim_buf_delete(tmp_preview_buf, { force = true })
  expect.equality(fzf_exec_called, true)
  expect.equality(chosen, { id = "two" })
  expect.equality(captured_preview, { "preview:two" })
end

T["picker.select supports optional telescope adapter with previewer"] = function()
  local preview_buf = vim.api.nvim_create_buf(false, true)
  local telescope_called = false

  package.loaded["telescope.finders"] = {
    new_table = function(tbl)
      return tbl
    end,
  }
  package.loaded["telescope.config"] = {
    values = {
      generic_sorter = function()
        return {}
      end,
    },
  }
  package.loaded["telescope.previewers"] = {
    new_buffer_previewer = function(spec)
      return spec
    end,
  }
  local selected_entry = { value = { id = "beta" } }
  package.loaded["telescope.actions"] = {
    select_default = {
      replace = function(_, fn)
        fn()
      end,
    },
    close = function() end,
  }
  package.loaded["telescope.actions.state"] = {
    get_selected_entry = function()
      return selected_entry
    end,
  }
  package.loaded["telescope.pickers"] = {
    new = function(_, opts)
      return {
        find = function()
          telescope_called = true
          assert(opts.previewer, "expected telescope previewer")
          opts.previewer.define_preview({ state = { bufnr = preview_buf } }, selected_entry)
          opts.attach_mappings(0)
        end,
      }
    end,
  }

  local chosen = nil
  picker.select({ { id = "alpha" }, { id = "beta" } }, {
    prompt = "Select",
    format_item = function(item)
      return item.id
    end,
    preview_item = function(item)
      return { "tel:" .. item.id }
    end,
  }, function(item)
    chosen = item
  end)

  local preview_lines = vim.api.nvim_buf_get_lines(preview_buf, 0, -1, false)
  vim.api.nvim_buf_delete(preview_buf, { force = true })

  expect.equality(telescope_called, true)
  expect.equality(chosen, { id = "beta" })
  expect.equality(preview_lines, { "tel:beta" })
end

return T

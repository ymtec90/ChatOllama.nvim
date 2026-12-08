local new_set = MiniTest.new_set
local expect = MiniTest.expect

local validator = dofile("tests/validate_prompts.lua")

local tmp_dirs = {}

local function make_temp_prompts(files)
  local base = vim.fn.tempname()
  vim.fn.mkdir(base, "p")
  table.insert(tmp_dirs, base)
  for rel, content in pairs(files) do
    local full = base .. "/" .. rel
    vim.fn.mkdir(vim.fn.fnamemodify(full, ":h"), "p")
    local fd = assert(io.open(full, "w"))
    fd:write(content)
    fd:close()
  end
  return base
end

local T = new_set({
  hooks = {
    post_case = function()
      for _, dir in ipairs(tmp_dirs) do
        vim.fn.delete(dir, "rf")
      end
      tmp_dirs = {}
    end,
  },
})

T["accepts absent directory during early phases"] = function()
  local ok, errs = validator.validate_dir(vim.fn.tempname() .. "_nonexistent")
  expect.equality(ok, true)
  expect.equality(errs, {})
end

T["accepts valid templates"] = function()
  local dir = make_temp_prompts({
    ["coding/fix_bugs.md"] = [[---
id: fix_bugs
title: Fix Bugs
category: coding
mode: edit
---
Fix bugs in {{input}}
]],
    ["agent/coder.md"] = [[---
id: agent_coder
title: Agent Coder
category: agent
mode: agent
---
Solve task: {{input}}
]],
  })

  local ok, errs = validator.validate_dir(dir)
  expect.equality(ok, true)
  expect.equality(errs, {})
end

T["rejects missing required fields and empty body"] = function()
  local dir = make_temp_prompts({
    ["coding/broken.md"] = [[---
id: broken_prompt
category: coding
---
   
]],
  })

  local ok, errs = validator.validate_dir(dir)
  expect.equality(ok, false)
  local joined = table.concat(errs, "\n")
  expect.equality(joined:match("missing required field 'title'") ~= nil, true)
  expect.equality(joined:match("missing required field 'mode'") ~= nil, true)
  expect.equality(joined:match("prompt body cannot be empty") ~= nil, true)
end

T["rejects duplicate template ids"] = function()
  local dir = make_temp_prompts({
    ["a/one.md"] = [[---
id: dup_id
title: One
category: coding
mode: chat
---
Prompt one
]],
    ["b/two.md"] = [[---
id: dup_id
title: Two
category: coding
mode: chat
---
Prompt two
]],
  })

  local ok, errs = validator.validate_dir(dir)
  expect.equality(ok, false)
  expect.equality(table.concat(errs, "\n"):match("duplicate id 'dup_id'") ~= nil, true)
end

T["rejects missing closing frontmatter delimiter"] = function()
  local dir = make_temp_prompts({
    ["coding/unclosed.md"] = [[---
id: unclosed
title: Unclosed
category: coding
mode: chat
Prompt body without delimiter
]],
  })

  local ok, errs = validator.validate_dir(dir)
  expect.equality(ok, false)
  expect.equality(table.concat(errs, "\n"):match("Missing closing YAML frontmatter delimiter") ~= nil, true)
end

T["rejects external URLs in frontmatter"] = function()
  local dir = make_temp_prompts({
    ["coding/remote.md"] = [[---
id: remote_ref
title: Remote
category: coding
mode: chat
source: https://example.com/prompts.csv
---
Prompt body
]],
  })

  local ok, errs = validator.validate_dir(dir)
  expect.equality(ok, false)
  expect.equality(table.concat(errs, "\n"):match("external URL not allowed") ~= nil, true)
end

return T

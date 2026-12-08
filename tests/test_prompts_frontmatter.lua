local new_set = MiniTest.new_set
local expect = MiniTest.expect

local fm = require("chatollama.prompts.frontmatter")

local T = new_set()

T["parses scalars, inline arrays, block lists, object lists, and nested maps"] = function()
  local doc = [[---
id: fix_bugs
title: "Fix Bugs: Edge"
category: coding
mode: edit
enabled: true
weight: 10
tags: [lua, neovim]
tools: []
variables:
  - name: filetype
    source: buffer_filetype
  - name: lang
    source: user_arg
    default: english
params:
  temperature: 0.1
  max_output_tokens: 512
---
Fix bugs in {{filetype}} ({{lang}}):
{{input}}
]]

  local parsed = fm.parse(doc)
  expect.equality(parsed.errors, {})
  expect.equality(parsed.meta.id, "fix_bugs")
  expect.equality(parsed.meta.title, "Fix Bugs: Edge")
  expect.equality(parsed.meta.enabled, true)
  expect.equality(parsed.meta.weight, 10)
  expect.equality(parsed.meta.tags, { "lua", "neovim" })
  expect.equality(parsed.meta.tools, {})
  expect.equality(#parsed.meta.variables, 2)
  expect.equality(parsed.meta.variables[2].default, "english")
  expect.equality(parsed.meta.params.temperature, 0.1)
  expect.equality(parsed.meta.params.max_output_tokens, 512)

  local val = fm.validate(parsed.meta, parsed.body, parsed.line_map)
  expect.equality(val.ok, true)
  expect.equality(val.errors, {})
end

T["validates required fields, id pattern, category, mode, URLs, and body"] = function()
  local bad = fm.parse([[---
id: Invalid-ID
category: unknown_cat
mode: weird
source: https://example.com/file.csv
---
   
]])
  local val = fm.validate(bad.meta, bad.body, bad.line_map)
  expect.equality(val.ok, false)

  local msgs = {}
  for _, e in ipairs(val.errors) do
    table.insert(msgs, e.message)
  end
  local joined = table.concat(msgs, "\n")
  expect.equality(joined:match("Missing required field 'title'") ~= nil, true)
  expect.equality(joined:match("Invalid id 'Invalid%-ID'") ~= nil, true)
  expect.equality(joined:match("Invalid category 'unknown_cat'") ~= nil, true)
  expect.equality(joined:match("Invalid mode 'weird'") ~= nil, true)
  expect.equality(joined:match("External URL not allowed") ~= nil, true)
  expect.equality(joined:match("Prompt body cannot be empty") ~= nil, true)

  local num_id = fm.parse([[---
id: 123
title: Numeric ID
category: coding
mode: chat
---
Body
]])
  local num_val = fm.validate(num_id.meta, num_id.body, num_id.line_map)
  expect.equality(num_val.ok, false)
  expect.equality(num_val.errors[1].message:match("must be a string") ~= nil, true)
end

T["reports unclosed delimiter"] = function()
  local parsed = fm.parse([[---
id: broken
title: Broken
category: coding
mode: chat
body without closing delimiter
]])
  expect.equality(#parsed.errors, 1)
  expect.equality(parsed.errors[1].message:match("Missing closing YAML frontmatter delimiter") ~= nil, true)
end

T["renders placeholders with defaults and preserves percent signs"] = function()
  local meta = {
    variables = {
      { name = "lang", default = "portuguese" },
    },
  }
  local out = fm.render("Translate to {{lang}}:\n{{input}}\n{{missing}}", {
    input = "100% offline & %s safe",
  }, meta)
  expect.equality(out, "Translate to portuguese:\n100% offline & %s safe")
end

T["skeleton produces valid parseable template"] = function()
  local text = fm.skeleton({ id = "my_custom", category = "agent", mode = "agent" })
  local parsed = fm.parse(text)
  expect.equality(parsed.errors, {})
  local val = fm.validate(parsed.meta, parsed.body, parsed.line_map)
  expect.equality(val.ok, true)
  expect.equality(parsed.meta.id, "my_custom")
  expect.equality(parsed.meta.model_role, "agent")
end

return T

local new_set = MiniTest.new_set
local expect = MiniTest.expect

local utils = require("chatollama.utils")

local T = new_set()

T["table_shallow_copy"] = new_set()

T["table_shallow_copy"]["returns empty table for empty table"] = function()
  local tbl = {}
  local result = utils.table_shallow_copy(tbl)
  expect.equality(result, {})
  expect.equality(rawequal(tbl, result), false)
end

T["table_shallow_copy"]["copies all elements of a simple table"] = function()
  local tbl = { a = 1, b = 2, c = "test" }
  local result = utils.table_shallow_copy(tbl)
  expect.equality(result, tbl)
  expect.equality(rawequal(tbl, result), false)
end

T["table_shallow_copy"]["performs shallow copy of nested tables"] = function()
  local nested = { x = 1 }
  local tbl = { a = nested }
  local result = utils.table_shallow_copy(tbl)
  expect.equality(result, tbl)
  expect.equality(rawequal(tbl.a, result.a), true)
  expect.equality(rawequal(tbl, result), false)
end

T["table_shallow_copy"]["handles mixed key types"] = function()
  local tbl = { [1] = "one", ["two"] = 2, [true] = "boolean" }
  local result = utils.table_shallow_copy(tbl)
  expect.equality(result, tbl)
  expect.equality(rawequal(tbl, result), false)
end

T["collapsed_openai_params"] = new_set()

T["collapsed_openai_params"]["collapses function parameters into constants"] = function()
  local params = {
    model = function()
      return "lfm3:1.7b"
    end,
    temperature = 0.5,
  }
  local result = utils.collapsed_openai_params(params)
  expect.equality(result.model, "lfm3:1.7b")
  expect.equality(result.temperature, 0.5)
  expect.equality(type(params.model), "function")
end

T["split"] = new_set()

T["split"]["splits string by whitespace"] = function()
  local result = utils.split("hello world  test")
  expect.equality(result, { "hello", "world", "test" })
end

T["split"]["returns empty table for empty string"] = function()
  local result = utils.split("")
  expect.equality(result, {})
end

T["trimText"] = new_set()

T["trimText"]["does not trim if within maxLength"] = function()
  expect.equality(utils.trimText("hello", 10), "hello")
end

T["trimText"]["trims and adds ellipsis if exceeds maxLength"] = function()
  expect.equality(utils.trimText("hello world", 5), "he...")
end

T["replace_newlines_at_end"] = new_set()

T["replace_newlines_at_end"]["replaces trailing newlines with specified count"] = function()
  expect.equality(utils.replace_newlines_at_end("hello\n\n\n", 1), "hello\n")
  expect.equality(utils.replace_newlines_at_end("world", 2), "world\n\n")
end

T["match_indentation"] = new_set()

T["match_indentation"]["returns output unchanged if indentation already matches"] = function()
  local input = "  local function a()\n"
  local output = "  print('hello')\n"
  expect.equality(utils.match_indentation(input, output), output)
end

T["match_indentation"]["applies input indentation to output lines"] = function()
  local input = "    print(a)\n"
  local output = "a = 1\nb = 2\n"
  expect.equality(utils.match_indentation(input, output), "    a = 1\n    b = 2\n")
end

T["match_indentation"]["handles empty lines without adding trailing whitespace"] = function()
  local input = "  def func():\n"
  local output = "pass\n\nprint(1)\n"
  expect.equality(utils.match_indentation(input, output), "  pass\n\n  print(1)\n")
end

T["match_indentation"]["ignores leading newlines when finding indentation"] = function()
  local input = "\n\n  hello\n"
  local output = "\nworld\n"
  expect.equality(utils.match_indentation(input, output), "\n  world\n")
end

T["match_indentation"]["handles empty strings and strings without newlines"] = function()
  local input = "\t\tlocal a = 1"
  local output = "b = 2"
  expect.equality(utils.match_indentation(input, output), "\t\tb = 2")
end

return T

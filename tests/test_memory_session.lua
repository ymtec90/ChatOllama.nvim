local new_set = MiniTest.new_set
local expect = MiniTest.expect

local Config = require("chatollama.config")
local memory = require("chatollama.memory")
local system_mock = require("tests.helpers.system_mock")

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
      system_mock.restore()
      for _, d in ipairs(tmp_dirs) do
        vim.fn.delete(d, "rf")
      end
      tmp_dirs = {}
    end,
  },
})

T["session_path isolates workspaces under data dir by default"] = function()
  local ws1 = make_dir()
  local ws2 = make_dir()
  local data_dir = make_dir()

  local p1 = memory.session_path(ws1, { data_dir = data_dir })
  local p2 = memory.session_path(ws2, { data_dir = data_dir })
  expect.no_equality(p1, p2)
  expect.equality(vim.startswith(p1, data_dir .. "/"), true)

  local wp = memory.session_path(ws1, { storage = "workspace" })
  expect.equality(vim.endswith(wp, "/.chatollama/history.json"), true)
end

T["save, load, and clear persist workspace session with sliding window and char cap"] = function()
  local ws = make_dir()
  local data_dir = make_dir()

  Config.setup({
    preset = "edge_8gb",
    memory = { max_messages = 4, compress_chars = 600 },
  })

  local msgs = {}
  for i = 1, 6 do
    table.insert(
      msgs,
      { role = i % 2 == 1 and "user" or "assistant", content = string.format("msg-%d-%s", i, string.rep("x", 150)) }
    )
  end

  local ok, spath = memory.save({
    persona = "pm_tech_lead",
    mode = "chat",
    summary = "Decided on modular Lua core.",
    messages = msgs,
  }, ws, { data_dir = data_dir })

  expect.equality(ok, true)
  expect.equality(vim.fn.filereadable(spath), 1)

  local loaded, info = memory.load(ws, { data_dir = data_dir })
  expect.equality(info.source, "session")
  expect.equality(loaded.persona, "pm_tech_lead")
  expect.equality(loaded.summary, "Decided on modular Lua core.")
  expect.equality(#loaded.messages <= 4, true)
  expect.equality(loaded.messages[#loaded.messages].content:match("^msg%-6%-") ~= nil, true)

  expect.equality(memory.clear(ws, { data_dir = data_dir }), true)
  local after_clear, info_after = memory.load(ws, { data_dir = data_dir, import_pm_agent_history = false })
  expect.equality(after_clear, nil)
  expect.equality(info_after.source, "none")
end

T["auto-imports .pm-agent-history.json without modifying original file"] = function()
  local ws = make_dir()
  local data_dir = make_dir()

  local legacy_payload = vim.json.encode({
    { role = "user", content = "Design a modular RAG pipeline" },
    { role = "assistant", content = "Split ingestion, embedding, and cosine search." },
  })
  local legacy_file = ws .. "/.pm-agent-history.json"
  local fd = assert(io.open(legacy_file, "w"))
  fd:write(legacy_payload)
  fd:close()

  local loaded, info = memory.load(ws, { data_dir = data_dir })
  expect.equality(info.source, "pm_agent")
  expect.equality(info.imported, 2)
  expect.equality(#loaded.messages, 2)
  expect.equality(loaded.messages[1].content, "Design a modular RAG pipeline")

  -- Original file remains intact
  expect.equality(vim.fn.filereadable(legacy_file), 1)

  -- Explicit import_pm_agent merges and saves into session store
  local ok_imp, count = memory.import_pm_agent(ws, { data_dir = data_dir })
  expect.equality(ok_imp, true)
  expect.equality(count, 2)
  local saved, saved_info = memory.load(ws, { data_dir = data_dir, import_pm_agent_history = false })
  expect.equality(saved_info.source, "session")
  expect.equality(#saved.messages, 2)
end

T["compact offline and LLM summarize older turns while preserving recent ones"] = function()
  local msgs = {
    { role = "user", content = "First requirement: zero external dependencies." },
    { role = "assistant", content = "Agreed: use vim.system and native extmarks." },
    { role = "user", content = "Latest turn question." },
    { role = "assistant", content = "Latest turn answer." },
  }

  local offline_res = nil
  memory.compact(msgs, { offline = true, keep_recent = 2 }, function(res)
    offline_res = res
  end)
  expect.equality(offline_res.ok, true)
  expect.equality(offline_res.mode, "offline")
  expect.equality(#offline_res.messages, 2)
  expect.equality(offline_res.messages[1].content, "Latest turn question.")
  expect.equality(offline_res.summary:match("zero external dependencies") ~= nil, true)

  system_mock.install(function(cmd)
    if cmd[#cmd]:match("/api/ps$") then
      return { code = 0, stdout = '{"models":[]}' }
    end
    return {
      code = 0,
      chunks = { '{"message":{"content":"- Zero deps invariant confirmed."}}\n{"done":true}\n' },
    }
  end)

  local llm_res = nil
  memory.compact(msgs, { keep_recent = 2 }, function(res)
    llm_res = res
  end)
  vim.wait(500, function()
    return llm_res ~= nil
  end, 10)

  expect.equality(llm_res.ok, true)
  expect.equality(llm_res.mode, "llm")
  expect.equality(llm_res.summary, "- Zero deps invariant confirmed.")
  expect.equality(#llm_res.messages, 2)

  local ws = make_dir()
  local out_md = ws .. "/adr.md"
  local md, err = memory.export_markdown({
    workspace = ws,
    persona = "pm_tech_lead",
    summary = llm_res.summary,
    messages = llm_res.messages,
  }, out_md)
  expect.equality(err, nil)
  expect.equality(md:match("## Compacted Summary") ~= nil, true)
  expect.equality(vim.fn.filereadable(out_md), 1)
end

return T

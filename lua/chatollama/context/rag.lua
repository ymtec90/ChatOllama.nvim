local Config = require("chatollama.config")
local policy = require("chatollama.agent.policy")
local list_files = require("chatollama.agent.tools.list_files")
local search_grep = require("chatollama.agent.tools.search_grep")
local providers = require("chatollama.providers")

local M = {}

local DEFAULT_CHUNK_SIZE = 40
local DEFAULT_OVERLAP = 5
local MAX_FILES = 25
local MAX_CHUNKS = 80
local MAX_FILE_BYTES = 512 * 1024
local MAX_FILE_LINES = 2000
local MAX_WORKSPACE_CHUNKS = 200

---@type table<string, { files: table<string, { mtime: number, last_used: integer, chunks: table[] }>, seq: integer }>
local store = {}

---@param root string
---@return { files: table<string, { mtime: number, last_used: integer, chunks: table[] }>, seq: integer }
local function ensure_workspace(root)
  if not store[root] then
    store[root] = { files = {}, seq = 0 }
  end
  return store[root]
end

---@param ws { files: table<string, { mtime: number, last_used: integer, chunks: table[] }>, seq: integer }
local function enforce_workspace_cap(ws)
  local total = 0
  local list = {}
  for path, entry in pairs(ws.files) do
    local count = #(entry.chunks or {})
    total = total + count
    table.insert(list, { path = path, last_used = entry.last_used or 0, count = count })
  end
  if total <= MAX_WORKSPACE_CHUNKS then
    return
  end
  table.sort(list, function(a, b)
    return a.last_used < b.last_used
  end)
  for _, item in ipairs(list) do
    if total <= MAX_WORKSPACE_CHUNKS then
      break
    end
    ws.files[item.path] = nil
    total = total - item.count
  end
end

---@param root? string
function M.clear(root)
  if root then
    local norm = policy.get_workspace_root({ workspace_root = root })
    store[norm] = nil
    return
  end
  store = {}
end

---@param root? string
---@return { files: integer, chunks: integer }
function M.stats(root)
  local norm = policy.get_workspace_root({ workspace_root = root })
  local ws = store[norm]
  if not ws then
    return { files = 0, chunks = 0 }
  end
  local files_count = 0
  local chunks_count = 0
  for _, entry in pairs(ws.files) do
    files_count = files_count + 1
    chunks_count = chunks_count + #(entry.chunks or {})
  end
  return { files = files_count, chunks = chunks_count }
end

---@param lines string[]
---@param opts? { file?: string, chunk_size?: integer, overlap?: integer }
---@return table[]
function M.chunk_lines(lines, opts)
  opts = opts or {}
  local chunk_size = math.max(1, math.floor(tonumber(opts.chunk_size) or DEFAULT_CHUNK_SIZE))
  local overlap = math.max(0, math.min(chunk_size - 1, math.floor(tonumber(opts.overlap) or DEFAULT_OVERLAP)))
  local step = math.max(1, chunk_size - overlap)
  local total = type(lines) == "table" and #lines or 0
  if total == 0 then
    return {}
  end

  local chunks = {}
  local start_idx = 1
  while start_idx <= total do
    local end_idx = math.min(total, start_idx + chunk_size - 1)
    local slice = {}
    for i = start_idx, end_idx do
      table.insert(slice, lines[i])
    end
    local text = table.concat(slice, "\n")
    if vim.trim(text) ~= "" then
      table.insert(chunks, {
        file = opts.file or "unknown",
        start_line = start_idx,
        end_line = end_idx,
        text = text,
      })
    end
    if end_idx >= total then
      break
    end
    start_idx = start_idx + step
  end
  return chunks
end

---@param a? number[]
---@param b? number[]
---@return number
function M.cosine_similarity(a, b)
  if type(a) ~= "table" or type(b) ~= "table" or #a == 0 or #a ~= #b then
    return 0
  end
  local dot = 0
  local norm_a = 0
  local norm_b = 0
  for i = 1, #a do
    local va = tonumber(a[i]) or 0
    local vb = tonumber(b[i]) or 0
    dot = dot + (va * vb)
    norm_a = norm_a + (va * va)
    norm_b = norm_b + (vb * vb)
  end
  local denom = math.sqrt(norm_a) * math.sqrt(norm_b)
  if denom == 0 then
    return 0
  end
  return dot / denom
end

---@param safe_path string
---@return string[]?, number
local function read_lines_with_mtime(safe_path)
  local stat = vim.uv.fs_stat(safe_path)
  if not stat or stat.type ~= "file" then
    return nil, 0
  end
  local mtime = (stat.mtime and stat.mtime.sec) or 0
  if (stat.size or 0) > MAX_FILE_BYTES then
    return nil, mtime
  end
  local fd = io.open(safe_path, "r")
  if not fd then
    return nil, mtime
  end
  local lines = {}
  for line in fd:lines() do
    table.insert(lines, line)
    if #lines >= MAX_FILE_LINES then
      break
    end
  end
  fd:close()
  return lines, mtime
end

---@param paths string[]
---@param opts? { workspace_root?: string, max_files?: integer, max_chunks?: integer, on_transition?: fun(msg: string) }
---@param cb fun(res: { ok: boolean, indexed_files?: integer, total_chunks?: integer, error?: string })
---@return { cancel: fun() }
function M.index_files(paths, opts, cb)
  opts = opts or {}
  local root = policy.get_workspace_root(opts)
  local ws = ensure_workspace(root)
  local max_files = math.max(1, math.floor(tonumber(opts.max_files) or MAX_FILES))
  local max_chunks = math.max(1, math.floor(tonumber(opts.max_chunks) or MAX_CHUNKS))

  local pending_chunks = {}
  local pending_by_file = {}
  local touched_files = 0
  local total_chunks_in_ws = 0

  for _, fpath in ipairs(paths or {}) do
    if touched_files >= max_files or #pending_chunks >= max_chunks then
      break
    end
    local safe_path = select(1, policy.resolve_safe_path(fpath, root))
    if safe_path then
      local lines, mtime = read_lines_with_mtime(safe_path)
      if lines then
        touched_files = touched_files + 1
        local cached = ws.files[safe_path]
        if cached and cached.mtime == mtime and #(cached.chunks or {}) > 0 then
          ws.seq = ws.seq + 1
          cached.last_used = ws.seq
          total_chunks_in_ws = total_chunks_in_ws + #cached.chunks
        else
          local rel = vim.startswith(safe_path, root .. "/") and safe_path:sub(#root + 2) or safe_path
          local chunks = M.chunk_lines(lines, { file = rel })
          local room = max_chunks - #pending_chunks
          if #chunks > room then
            chunks = vim.list_slice(chunks, 1, room)
          end
          if #chunks > 0 then
            ws.seq = ws.seq + 1
            pending_by_file[safe_path] = { mtime = mtime, last_used = ws.seq, chunks = chunks }
            for _, chunk in ipairs(chunks) do
              table.insert(pending_chunks, chunk)
            end
          end
        end
      end
    end
  end

  if #pending_chunks == 0 then
    cb({ ok = true, indexed_files = touched_files, total_chunks = total_chunks_in_ws })
    return { cancel = function() end }
  end

  local inputs = {}
  for _, chunk in ipairs(pending_chunks) do
    table.insert(
      inputs,
      string.format("File: %s (%d-%d)\n%s", chunk.file, chunk.start_line, chunk.end_line, chunk.text)
    )
  end

  local cancelled = false
  local inner_handle = providers.embed({ input = inputs }, function(res)
    if cancelled then
      return
    end
    if not res.ok or type(res.embeddings) ~= "table" or #res.embeddings ~= #pending_chunks then
      cb({
        ok = false,
        error = res.error or "Embedding provider failed during RAG indexing",
      })
      return
    end

    for idx, chunk in ipairs(pending_chunks) do
      chunk.vector = res.embeddings[idx]
    end
    for safe_path, entry in pairs(pending_by_file) do
      ws.files[safe_path] = entry
      total_chunks_in_ws = total_chunks_in_ws + #entry.chunks
    end
    enforce_workspace_cap(ws)

    cb({
      ok = true,
      indexed_files = touched_files,
      total_chunks = total_chunks_in_ws,
    })
  end, { on_transition = opts.on_transition })

  return {
    cancel = function()
      cancelled = true
      if inner_handle and inner_handle.cancel then
        inner_handle.cancel()
      end
    end,
  }
end

---@param root string
---@return string[]
local function collect_candidate_paths(root)
  local paths = {}
  local seen = {}
  for _, bufnr in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_loaded(bufnr) then
      local name = vim.api.nvim_buf_get_name(bufnr)
      if name ~= "" then
        local safe = select(1, policy.resolve_safe_path(name, root))
        if safe and not seen[safe] then
          seen[safe] = true
          table.insert(paths, safe)
        end
      end
    end
  end

  if #paths == 0 then
    list_files.run({ path = ".", depth = 2 }, { workspace_root = root }, function(res)
      if res.ok and type(res.entries) == "table" then
        for _, entry in ipairs(res.entries) do
          if not vim.endswith(entry, "/") and #paths < 15 then
            table.insert(paths, entry)
          end
        end
      end
    end)
  end

  return paths
end

---@param query string
---@param opts table
---@param cb fun(res: table)
local function fallback_grep_search(query, opts, cb)
  search_grep.run(
    { pattern = query, path = "." },
    { workspace_root = opts.workspace_root, use_rg = opts.use_rg },
    function(g)
      if not g.ok then
        cb({
          ok = true,
          level = "C",
          fallback = true,
          results = {},
          content = g.error or string.format("No matches for '%s'", query),
        })
        return
      end
      local k = math.max(1, math.floor(tonumber(opts.top_k) or 5))
      local matches = vim.list_slice(g.matches or {}, 1, k)
      cb({
        ok = true,
        level = "C",
        fallback = true,
        results = matches,
        content = #matches > 0 and table.concat(matches, "\n") or string.format("No matches for '%s'", query),
      })
    end
  )
end

---@param query string
---@param opts? { workspace_root?: string, paths?: string[], top_k?: integer, use_rg?: boolean, decision_healthy?: boolean, on_transition?: fun(msg: string) }
---@param cb fun(res: table)
---@return { cancel: fun() }
function M.search(query, opts, cb)
  opts = opts or {}
  if vim.tbl_isempty(Config.options) then
    Config.setup()
  end

  if type(query) ~= "string" or vim.trim(query) == "" then
    cb({ ok = false, error = "Search query must be a non-empty string" })
    return { cancel = function() end }
  end

  local cancelled = false
  local active_handle = nil
  local function safe_cb(res)
    if not cancelled then
      cb(res)
    end
  end

  local handle = {
    cancel = function()
      cancelled = true
      if active_handle and active_handle.cancel then
        active_handle.cancel()
      end
    end,
  }

  local cfg = Config.options
  local models = cfg.models or {}
  local embed_enabled = models.embed and models.embed.enabled == true
  if not embed_enabled then
    fallback_grep_search(query, opts, safe_cb)
    return handle
  end

  local root = policy.get_workspace_root(opts)
  local paths = opts.paths or collect_candidate_paths(root)
  if #paths == 0 then
    fallback_grep_search(query, opts, safe_cb)
    return handle
  end

  active_handle = M.index_files(paths, { workspace_root = root, on_transition = opts.on_transition }, function(idx_res)
    if cancelled then
      return
    end
    if not idx_res.ok then
      fallback_grep_search(query, opts, safe_cb)
      return
    end

    active_handle = providers.embed({ input = query }, function(q_res)
      if cancelled then
        return
      end
      if not q_res.ok or type(q_res.embeddings) ~= "table" or type(q_res.embeddings[1]) ~= "table" then
        fallback_grep_search(query, opts, safe_cb)
        return
      end

      local qvec = q_res.embeddings[1]
      local ws = ensure_workspace(root)
      local scored = {}
      for _, entry in pairs(ws.files) do
        for _, chunk in ipairs(entry.chunks or {}) do
          if chunk.vector then
            table.insert(scored, {
              file = chunk.file,
              start_line = chunk.start_line,
              end_line = chunk.end_line,
              text = chunk.text,
              score = M.cosine_similarity(qvec, chunk.vector),
            })
          end
        end
      end

      table.sort(scored, function(a, b)
        return a.score > b.score
      end)

      local top_k = math.max(1, math.floor(tonumber(opts.top_k) or 5))
      local results = vim.list_slice(scored, 1, top_k)
      local formatted = {}
      for _, r in ipairs(results) do
        table.insert(
          formatted,
          string.format("%s:%d-%d (score=%.3f)\n%s", r.file, r.start_line, r.end_line, r.score, r.text)
        )
      end

      local level = (opts.decision_healthy == true)
          and providers.detect_fallback_level(cfg, nil, { decision_healthy = true })
        or "B"
      safe_cb({
        ok = true,
        level = level == "A" and "A" or "B",
        fallback = false,
        results = results,
        content = #formatted > 0 and table.concat(formatted, "\n\n") or string.format("No matches for '%s'", query),
      })
    end, { on_transition = opts.on_transition })
  end)

  return handle
end

return M

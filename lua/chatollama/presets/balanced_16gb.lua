local M = {}

M.name = "balanced_16gb"
M.aliases = {}
M.description = "Desktop/Laptop 4-8 physical cores · 16 GB+ RAM (coexist_embed)"

---@param opts? ChatOllamaPresetOpts
---@return table
function M.build(opts)
  opts = opts or {}
  local physical_cores = tonumber(opts.physical_cores) or 4
  local num_thread = math.max(2, physical_cores - 1)
  local num_ctx = opts.low_power and 4096 or 8192

  return {
    preset = M.name,
    inference = {
      num_thread = num_thread,
      num_batch = 256,
      num_ctx = num_ctx,
      low_power_num_ctx = 4096,
      max_output_tokens = 1536,
      keep_alive = "5m",
      memory_policy = "coexist_embed",
      ram_budget_mb = 8192,
    },
    models = {
      chat = { model = "lfm3:1.7b-q4_K_M", temperature = 0.2 },
      edit = { model = "lfm3:1.7b-q4_K_M", temperature = 0.1 },
      agent = { model = "lfm3:1.7b-q4_K_M", temperature = 0.15 },
      embed = { model = "lfm2.5-embedding:350m", enabled = true },
      router = { model = "d1-omni:600m", enabled = false },
    },
    agent = {
      max_steps = 10,
      rag = {
        auto_index = false,
        project_max_files = 60,
        project_max_chunks = 200,
        batch_size = 25,
      },
    },
    basket = {
      max_files = 16,
      max_lines_per_file = 300,
    },
    memory = {
      max_messages = 20,
      compress_chars = 24000,
    },
  }
end

return M

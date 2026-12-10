---@class ChatOllamaPresetOpts
---@field low_power? boolean
---@field physical_cores? integer

local M = {}

M.name = "edge_8gb"
M.aliases = { "hackintosh_i5_7300u_8gb" }
M.description = "Hackintosh macOS Sequoia · Intel Core i5-7300U (2C/4T, 15W TDP, AVX2) · 8 GB RAM"

---@param opts? ChatOllamaPresetOpts
---@return table
function M.build(opts)
  opts = opts or {}
  local num_ctx = opts.low_power and 2048 or 4096

  return {
    preset = M.name,
    inference = {
      num_thread = 2,
      num_batch = 64,
      num_ctx = num_ctx,
      low_power_num_ctx = 2048,
      max_output_tokens = 768,
      keep_alive = "45s",
      memory_policy = "single_active",
      ram_budget_mb = 2200,
    },
    models = {
      chat = { model = "lfm3:1.7b-q4_K_M", temperature = 0.2 },
      edit = { model = "lfm3:1.7b-q4_K_M", temperature = 0.1 },
      agent = { model = "lfm3:1.7b-q4_K_M", temperature = 0.15 },
      embed = { model = "lfm2.5-embedding:350m", enabled = false },
      router = { model = "d1-omni:600m", enabled = false },
    },
    agent = {
      max_steps = 5,
      rag = {
        auto_index = false,
        project_max_files = 25,
        project_max_chunks = 80,
        batch_size = 20,
      },
    },
    basket = {
      max_files = 8,
      max_lines_per_file = 150,
    },
    memory = {
      max_messages = 10,
      compress_chars = 12000,
    },
  }
end

return M

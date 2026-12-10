local Config = require("chatollama.config")

local M = {}

---@param n? number
---@return string
function M.format_tokens(n)
  local count = tonumber(n) or 0
  if count >= 1000 then
    return string.format("%.1fk", count / 1000)
  end
  return tostring(math.floor(count))
end

---@param state? table
---@return string
function M.format(state)
  state = state or {}
  local cfg = Config.options or {}
  local inf = cfg.inference or {}
  local models = cfg.models or {}
  local role = state.role or "chat"
  local role_cfg = models[role] or models.chat or {}

  local preset = state.preset or cfg.preset or Config.active_preset or "edge_8gb"
  local model = state.model or role_cfg.model or "lfm3:1.7b-q4_K_M"
  local ctx_used = M.format_tokens(state.ctx_used or 0)
  local ctx_max = M.format_tokens(state.ctx_max or inf.num_ctx or 4096)

  local parts = {
    string.format("[%s]", preset),
  }

  if type(state.persona) == "string" and state.persona ~= "" then
    table.insert(parts, "@" .. state.persona)
  end

  table.insert(parts, model)
  table.insert(parts, string.format("ctx %s/%s", ctx_used, ctx_max))

  local tps = tonumber(state.tokens_per_second)
  if tps and tps > 0 then
    table.insert(parts, string.format("%.1f tok/s", tps))
  else
    table.insert(parts, "-- tok/s")
  end

  if state.ram_gb and tonumber(state.ram_gb) then
    table.insert(parts, string.format("RAM ~%.1f GB", tonumber(state.ram_gb)))
  elseif state.ram_mb and tonumber(state.ram_mb) then
    table.insert(parts, string.format("RAM ~%.1f GB", tonumber(state.ram_mb) / 1024))
  end

  local bcount = tonumber(state.basket_count)
  if bcount and bcount > 0 then
    table.insert(parts, string.format("basket:%d", math.floor(bcount)))
  end

  if type(state.status) == "string" and state.status ~= "" then
    table.insert(parts, "[" .. state.status .. "]")
  end

  return table.concat(parts, " · ")
end

---@param winid? integer
---@param state? table
---@return string?
function M.apply(winid, state)
  local ui_cfg = Config.options and Config.options.ui
  if ui_cfg and ui_cfg.show_winbar == false then
    return nil
  end
  if not winid or not vim.api.nvim_win_is_valid(winid) then
    return nil
  end

  local text = M.format(state)
  local escaped = text:gsub("%%", "%%%%")
  vim.api.nvim_set_option_value("winbar", " " .. escaped, { win = winid })
  return text
end

return M

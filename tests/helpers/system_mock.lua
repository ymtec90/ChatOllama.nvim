local M = {}

local original_system = nil

---@class SystemMockCall
---@field cmd string[]
---@field opts table

---@type SystemMockCall[]
M.calls = {}

---@param handler fun(cmd: string[], opts: table): table?
function M.install(handler)
  if original_system == nil then
    original_system = vim.system
  end
  M.calls = {}

  ---@diagnostic disable-next-line: duplicate-set-field
  vim.system = function(cmd, opts, on_exit)
    opts = opts or {}
    table.insert(M.calls, { cmd = cmd, opts = opts })

    local spec = handler(cmd, opts) or {}
    local killed_signal = nil
    local exit_code = spec.code or 0
    local stdout_data = spec.stdout or ""
    local stderr_data = spec.stderr or ""
    local chunks = spec.chunks

    local proc = {}

    function proc:kill(signal)
      killed_signal = signal or "sigterm"
      self.killed = true
      self.killed_signal = killed_signal
    end

    function proc:is_closing()
      return self.killed == true
    end

    function proc:wait(_timeout)
      return {
        code = killed_signal and 143 or exit_code,
        signal = killed_signal and 15 or 0,
        stdout = stdout_data,
        stderr = stderr_data,
      }
    end

    if type(opts.stdout) == "function" then
      vim.schedule(function()
        if killed_signal then
          return
        end
        if type(chunks) == "table" then
          for _, chunk in ipairs(chunks) do
            if killed_signal then
              return
            end
            opts.stdout(nil, chunk)
          end
        elseif stdout_data ~= "" then
          opts.stdout(nil, stdout_data)
        end
        opts.stdout(nil, nil)
      end)
    end

    if type(opts.stderr) == "function" then
      vim.schedule(function()
        if stderr_data ~= "" then
          opts.stderr(nil, stderr_data)
        end
        opts.stderr(nil, nil)
      end)
    end

    local cb = on_exit
    if type(cb) == "function" then
      vim.schedule(function()
        cb({
          code = killed_signal and 143 or exit_code,
          signal = killed_signal and 15 or 0,
          stdout = stdout_data,
          stderr = stderr_data,
        })
      end)
    end

    return proc
  end
end

function M.restore()
  if original_system ~= nil then
    vim.system = original_system
    original_system = nil
  end
  M.calls = {}
end

return M

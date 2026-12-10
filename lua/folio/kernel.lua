-- Talks to python/folio_sidecar.py over stdio (one JSON object per line).
local M = {}

local Kernel = {}
Kernel.__index = Kernel

local SIDECAR = vim.fs.joinpath(
  vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h"),
  "python",
  "folio_sidecar.py"
)

--- opts: { python, name, cwd, on_event = function(event) }
function M.new(opts)
  return setmetatable({
    python = opts.python,
    name = opts.name or "python3",
    cwd = opts.cwd,
    on_event = opts.on_event,
    state = "stopped",
    next_req = 0,
    job = nil,
  }, Kernel)
end

function Kernel:alive()
  return self.job ~= nil
end

function Kernel:start()
  if self.job then
    return
  end
  local partial, stderr = "", {}
  local job = vim.fn.jobstart({ self.python, "-u", SIDECAR }, {
    cwd = self.cwd,
    on_stdout = function(_, data)
      data[1] = partial .. data[1]
      partial = table.remove(data)
      for _, line in ipairs(data) do
        if line ~= "" then
          local ok, ev = pcall(vim.json.decode, line)
          if ok then
            if ev.type == "status" then
              self.state = ev.state
            end
            self.on_event(ev)
          end
        end
      end
    end,
    on_stderr = function(_, data)
      vim.list_extend(stderr, data)
      -- keep only the tail, enough to explain a crash
      while #stderr > 40 do
        table.remove(stderr, 1)
      end
    end,
    on_exit = function(_, code)
      self.job = nil
      self.state = "stopped"
      local msg = vim.trim(table.concat(stderr, "\n"))
      self.on_event({ type = "exit", code = code, stderr = msg })
    end,
  })
  if job <= 0 then
    self.on_event({ type = "fatal", message = "could not run python: " .. tostring(self.python) })
    return
  end
  self.job = job
  self.state = "starting"
  self:send({ op = "start", kernel = self.name, cwd = self.cwd })
end

function Kernel:send(msg)
  if self.job then
    vim.fn.chansend(self.job, vim.json.encode(msg) .. "\n")
  end
end

--- Queue code for execution, returns the request id.
function Kernel:execute(code)
  self:start()
  self.next_req = self.next_req + 1
  self:send({ op = "execute", req = self.next_req, code = code })
  return self.next_req
end

function Kernel:interrupt()
  self:send({ op = "interrupt" })
end

function Kernel:restart()
  if self.job then
    self:send({ op = "restart" })
  else
    self:start()
  end
end

--- Ask the sidecar to shut the kernel down; wait briefly so no kernel is orphaned.
function Kernel:shutdown(wait_ms)
  local job = self.job
  if not job then
    return
  end
  self:send({ op = "shutdown" })
  vim.fn.chanclose(job, "stdin")
  if wait_ms and vim.fn.jobwait({ job }, wait_ms)[1] == -1 then
    vim.fn.jobstop(job)
  end
end

return M

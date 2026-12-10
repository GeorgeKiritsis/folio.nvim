-- Talks to python/folio_sidecar.py over stdio (one JSON object per line).
local M = {}

local Kernel = {}
Kernel.__index = Kernel

local SIDECAR = vim.fs.joinpath(
  vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h"),
  "python",
  "folio_sidecar.py"
)

--- opts: { python, name, cwd, display = {plot, table} | nil, on_event = function(event) }
function M.new(opts)
  return setmetatable({
    python = opts.python,
    name = opts.name or "python3",
    cwd = opts.cwd,
    display = opts.display,
    on_event = opts.on_event,
    state = "stopped",
    next_req = 0,
    next_plot = 0,
    plot_callbacks = {},
    started = false, -- kernel started (the process can run without one)
    job = nil,
  }, Kernel)
end

function Kernel:alive()
  return self.job ~= nil
end

--- Run the sidecar process; the kernel itself starts on the first start().
function Kernel:spawn()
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
            if ev.type == "braille" then
              local cb = self.plot_callbacks[ev.req]
              self.plot_callbacks[ev.req] = nil
              if cb then
                cb(ev)
              end
            else
              self.on_event(ev)
            end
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
      self.started = false
      self.state = "stopped"
      local callbacks = self.plot_callbacks
      self.plot_callbacks = {}
      for _, cb in pairs(callbacks) do
        cb({ error = "bridge exited" })
      end
      local msg = vim.trim(table.concat(stderr, "\n"))
      self.on_event({ type = "exit", code = code, stderr = msg })
    end,
  })
  if job <= 0 then
    self.on_event({ type = "fatal", message = "could not run python: " .. tostring(self.python) })
    return
  end
  self.job = job
end

function Kernel:start()
  self:spawn()
  if self.job and not self.started then
    self.started = true
    self.state = "starting"
    self:send({ op = "start", kernel = self.name, cwd = self.cwd, display = self.display })
  end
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

--- Render a base64 image as braille; cb receives { segments } or { error }.
function Kernel:braille(png, width, max_height, cb)
  self:spawn()
  if not self.job then
    return cb({ error = "bridge not running" })
  end
  self.next_plot = self.next_plot + 1
  local id = "b" .. self.next_plot
  self.plot_callbacks[id] = cb
  self:send({ op = "braille", req = id, png = png, width = width, max_height = max_height })
end

function Kernel:restart()
  if self.started then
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

-- Talks to python/folio_sidecar.py over stdio (one JSON object per line).
local M = {}

local Kernel = {}
Kernel.__index = Kernel

local SIDECAR = vim.fs.joinpath(
  vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h"),
  "python",
  "folio_sidecar.py"
)

--- opts: {
---   python,          -- interpreter for the sidecar (needs jupyter_client)
---   name,            -- kernelspec name
---   kernel_python,   -- run ipykernel with this python instead (conda env / venv)
---   cwd, display = {plot, table} | nil, on_event = function(event)
--- }
function M.new(opts)
  return setmetatable({
    python = opts.python,
    name = opts.name or "python3",
    kernel_python = opts.kernel_python,
    cwd = opts.cwd,
    display = opts.display,
    on_event = opts.on_event,
    state = "stopped",
    next_req = 0,
    next_cb = 0,
    callbacks = {}, -- braille / reply callbacks by request id
    started = false, -- kernel started (the process can run without one)
    remote = nil, -- connection file of an attached kernel
    job = nil,
  }, Kernel)
end

function Kernel:alive()
  return self.job ~= nil
end

function Kernel:label()
  if self.remote then
    return vim.fn.fnamemodify(self.remote, ":t:r")
  end
  return self.kernel_python and vim.fn.fnamemodify(self.kernel_python, ":h:h:t") or self.name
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
            if ev.type == "braille" or ev.type == "reply" then
              local cb = self.callbacks[ev.req]
              self.callbacks[ev.req] = nil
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
      local callbacks = self.callbacks
      self.callbacks = {}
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
    self:send({
      op = "start",
      kernel = self.name,
      python = self.kernel_python,
      cwd = self.cwd,
      display = self.display,
    })
  end
end

--- Shut the current kernel down and start another (kernelspec name and/or env python).
function Kernel:switch(name, kernel_python)
  self.name, self.kernel_python, self.remote = name or "python3", kernel_python, nil
  self:spawn()
  self.started = true
  self.state = "starting"
  self:send({ op = "switch", kernel = self.name, python = kernel_python, cwd = self.cwd, display = self.display })
end

--- Use a kernel that's already running: its connection file, on `ssh` host if given.
function Kernel:attach(connection_file, ssh)
  self.remote = ssh and (ssh .. ":" .. connection_file) or connection_file
  self:spawn()
  self.started = true
  self.state = "starting"
  self:send({ op = "attach", connection_file = connection_file, ssh = ssh, display = self.display })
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

local function request(self, prefix, msg, cb)
  self:spawn()
  if not self.job then
    return cb({ error = "bridge not running" })
  end
  self.next_cb = self.next_cb + 1
  local id = prefix .. self.next_cb
  self.callbacks[id] = cb
  msg.req = id
  self:send(msg)
end

--- Render a base64 image as braille; cb receives { segments } or { error }.
function Kernel:braille(png, width, max_height, cb)
  request(self, "b", { op = "braille", png = png, width = width, max_height = max_height }, cb)
end

--- Ask the kernel something (complete, inspect, expr, kernels, running); cb gets the reply.
--- Questions about the running kernel get { error = "no kernel" } until one is started.
function Kernel:ask(kind, params, cb)
  local msg = vim.tbl_extend("force", params or {}, { op = "ask", kind = kind })
  request(self, "r", msg, cb)
end

--- Evaluate a Python expression that returns a JSON string, in the kernel; cb(value, err).
function Kernel:eval_json(expr, cb)
  self:ask("expr", { expr = expr }, function(r)
    cb(r.value, r.error)
  end)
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

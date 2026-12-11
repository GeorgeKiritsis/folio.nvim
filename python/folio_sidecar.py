"""folio sidecar: bridges Neovim (JSON lines over stdio) and a Jupyter kernel.

Requests (stdin), one JSON object per line:
    {"op": "start", "kernel": "python3", "python": null, "cwd": "/path",
     "display": {"plot": {"width": 80, "max_height": 24}, "table": {"max_rows": 20, "max_cols": 30}}}
    {"op": "switch", ...same fields as start...}      stop the current kernel, start another
    {"op": "attach", "connection_file": "/path/kernel-1.json", "ssh": "user@host" | null, "display": {...}}
    {"op": "execute", "req": 1, "code": "print(1)"}
    {"op": "interrupt"} | {"op": "restart"} | {"op": "shutdown"}
    {"op": "ask", "req": "r1", "kind": "complete|inspect|expr|kernels|running", ...}
    {"op": "braille", "req": "b1", "png": "<base64>", "width": 80, "max_height": 24}

Events (stdout), one JSON object per line:
    {"type": "status", "state": "starting|idle|busy|restarting|dead"}
    {"type": "started", "req": 1}                       the kernel began running the cell
    {"type": "output", "req": 1, "output": {...nbformat output...}, "display_id": "..."}
    {"type": "update", "display_id": "...", "output": {...}}   update_display_data
    {"type": "clear", "req": 1, "wait": false}
    {"type": "done", "req": 1, "status": "ok|error|aborted", "execution_count": 3, "elapsed": 1.2}
    {"type": "reply", "req": "r1", ...}                 answer to "ask"
    {"type": "braille", "req": "b1", "segments": [[[text, color], ...], ...]} | {..., "error": "..."}
    {"type": "notice", "message": "..."} | {"type": "fatal", "message": "..."}

The process can run without a kernel: "braille" and the "kernels"/"running" questions
work before (or without) "start".
"""

import ast
import json
import os
import queue
import signal
import sys
import threading
import time
from concurrent.futures import ThreadPoolExecutor

_out_lock = threading.Lock()
HERE = os.path.dirname(os.path.abspath(__file__))

# How long a question (completion, hover...) may wait; a busy kernel answers only after
# the running cell, and an editor popup that late is worse than none. Remote kernels
# (ssh tunnels) need more than a local one.
ASK_TIMEOUT = 3


def send(obj):
    with _out_lock:
        sys.stdout.write(json.dumps(obj) + "\n")
        sys.stdout.flush()


try:
    from jupyter_client import BlockingKernelClient
    from jupyter_client.manager import KernelManager
except ImportError:
    send({
        "type": "fatal",
        "message": f"jupyter_client is not installed for {sys.executable} "
                   "(pip install jupyter_client ipykernel)",
    })
    sys.exit(1)

import folio_kernels  # noqa: E402 - needs jupyter_client


class Bridge:
    """Owns the kernel. Each thread makes and keeps its own client, since zmq sockets must
    not be shared across threads: the worker runs cells, the answer thread asks questions.
    Both connect through the same connection file; `conn_gen` tells them to reconnect.
    """

    def __init__(self):
        self.km = None  # None when attached to a kernel we didn't start
        self.conn = None  # connection file of the current kernel
        self.conn_gen = 0
        self.tunnel = None  # ssh process for remote kernels
        self.language = None
        self.jobs = queue.Queue()
        self.asks = queue.Queue()
        self.gen = 0  # bumped on restart/stop so in-flight executions bail out
        self.state = None
        self.display = None  # options for folio_kernel.install(), None = off
        threading.Thread(target=self._work, daemon=True).start()
        threading.Thread(target=self._answer, daemon=True).start()

    # -- kernel lifecycle ---------------------------------------------------

    def start(self, kernel, cwd, display=None, python=None):
        self.display = display
        self._status("starting")
        try:
            if python:
                ksm, kernel = folio_kernels.spec_for_python(python)
                self.km = KernelManager(kernel_name=kernel, kernel_spec_manager=ksm)
            else:
                self.km = KernelManager(kernel_name=kernel)
            self.km.start_kernel(cwd=cwd)
        except Exception as e:  # noqa: BLE001 - report anything to the editor
            self.km = None
            send({"type": "fatal", "message": f"could not start kernel '{python or kernel}': {e}"})
            self._status("dead")
            return
        self._use(self.km.connection_file)

    def attach(self, connection_file, display=None, ssh=None):
        """Use a kernel that's already running (local, or on `ssh` host)."""
        self.display = display
        self._status("starting")
        try:
            if ssh:
                connection_file, self.tunnel = folio_kernels.tunnel(ssh, connection_file)
            with open(connection_file, encoding="utf-8") as f:
                json.load(f)  # fail here, not in a thread, if it isn't a connection file
        except Exception as e:  # noqa: BLE001
            self._close_tunnel()
            send({"type": "fatal", "message": f"could not attach to {connection_file}: {e}"})
            self._status("dead")
            return
        self._use(connection_file)

    def _use(self, connection_file):
        self.conn = connection_file
        self.conn_gen += 1
        self.jobs.put({"connect": True})  # the worker connects, installs, reports idle

    def _client(self, **channels):
        c = BlockingKernelClient()
        c.load_connection_file(self.conn)
        c.start_channels(**channels)
        return c

    @staticmethod
    def _language(client):
        reply = Bridge._reply(client, client.kernel_info(), 10)
        info = (reply or {}).get("language_info", {})
        return (info.get("name") or "").lower()

    def interrupt(self):
        if self.km:
            self.km.interrupt_kernel()
        elif self.conn:
            # attached kernel: no process to signal, ask over the control channel
            c = self._client(shell=False, iopub=False, stdin=False, hb=False, control=True)
            c.control_channel.send(c.session.msg("interrupt_request", {}))
            time.sleep(0.2)
            c.stop_channels()

    def restart(self):
        if not self.km:
            send({"type": "notice", "message": "this kernel was attached, folio can't restart it"})
            return
        self.gen += 1
        self._drain()
        self._status("restarting")
        self.km.restart_kernel(now=True)
        self.jobs.put({"reinstall": True})

    def stop(self):
        """Leave the current kernel: shut it down if we started it, just disconnect if not."""
        self.gen += 1
        self._drain()
        self.conn = None
        self.conn_gen += 1
        self.jobs.put({"disconnect": True})
        if self.km:
            try:
                self.km.shutdown_kernel(now=True)
            except Exception:  # noqa: BLE001
                pass
            self.km = None
        self._close_tunnel()
        self.state = None

    def _close_tunnel(self):
        if self.tunnel:
            self.tunnel.terminate()
            self.tunnel = None

    def _install_code(self):
        """Code that teaches a Python kernel the extra outputs (braille figures, tables...)."""
        return "\n".join([
            "def _folio_install():",
            "    import sys",
            f"    sys.path.insert(0, {HERE!r})",
            "    try:",
            "        import folio_kernel",
            "        import json",
            f"        folio_kernel.install(**json.loads({json.dumps(self.display)!r}))",
            "    except Exception:",
            "        pass",
            "    finally:",
            f"        sys.path.remove({HERE!r})",
            "_folio_install()",
            "del _folio_install",
        ])

    def _setup(self, kc):
        """Wait for the kernel, learn its language, install the helpers, report idle."""
        kc.wait_for_ready(timeout=60)
        self.language = self._language(kc)
        if self.display and self.language == "python":
            msg_id = kc.execute(self._install_code(), silent=True, store_history=False, allow_stdin=False)
            self._reply(kc, msg_id, 30)
        # the first completion loads jedi (a second or two); do it now, not on the user's first "."
        self._reply(kc, kc.complete("import o", 8), 15)
        self._status("idle")

    # -- execution ----------------------------------------------------------

    def _status(self, state):
        if state != self.state:
            self.state = state
            send({"type": "status", "state": state})

    def _drain(self):
        """Abort everything still queued (after an error, interrupt or restart)."""
        while True:
            try:
                req = self.jobs.get_nowait()
            except queue.Empty:
                return
            if req.get("req") is not None:
                send({"type": "done", "req": req["req"], "status": "aborted"})

    def _work(self):
        kc, kc_gen = None, None
        while True:
            job = self.jobs.get()
            if kc is not None and (job.get("disconnect") or kc_gen != self.conn_gen):
                kc.stop_channels()
                kc = None
            if job.get("disconnect"):
                continue
            if self.conn is None:
                if job.get("req") is not None:
                    send({"type": "done", "req": job["req"], "status": "aborted"})
                continue
            try:
                if kc is None:
                    kc, kc_gen = self._client(), self.conn_gen
                    self._setup(kc)
                elif job.get("reinstall"):
                    self._setup(kc)
            except Exception as e:  # noqa: BLE001
                send({"type": "fatal", "message": f"lost the kernel: {e}"})
                self._status("dead")
                kc = None
                continue
            if job.get("connect") or job.get("reinstall"):
                continue
            if self._execute(kc, job) != "ok":
                self._drain()  # like Jupyter: an error stops the cells queued after it
            if self.jobs.empty():
                self._status("idle")

    def _alive(self, kc):
        return self.km.is_alive() if self.km else kc.is_alive()

    def _execute(self, kc, req):
        gen, rid = self.gen, req["req"]
        msg_id = kc.execute(req["code"], allow_stdin=False, stop_on_error=True)
        count, started = None, None
        while True:
            if self.gen != gen:
                send({"type": "done", "req": rid, "status": "aborted"})
                return "aborted"
            try:
                msg = kc.get_iopub_msg(timeout=0.1)
            except queue.Empty:
                if not self._alive(kc):
                    self._status("dead")
                    send({"type": "done", "req": rid, "status": "aborted"})
                    return "aborted"
                continue

            mtype, content = msg["msg_type"], msg["content"]
            # only this cell's messages; status from other clients (the question
            # client) would otherwise flip busy/idle under a running cell
            if msg["parent_header"].get("msg_id") != msg_id:
                continue

            if mtype == "status":
                if content["execution_state"] == "idle":
                    break
                self._status("busy")
            elif mtype == "execute_input":
                count = content.get("execution_count")
                started = time.monotonic()
                send({"type": "started", "req": rid})
            elif mtype == "stream":
                self._output(rid, {"output_type": "stream", "name": content["name"],
                                   "text": content["text"]})
            elif mtype in ("execute_result", "display_data"):
                out = {"output_type": mtype, "data": content["data"],
                       "metadata": content.get("metadata", {})}
                if mtype == "execute_result":
                    out["execution_count"] = content.get("execution_count")
                self._output(rid, out, (content.get("transient") or {}).get("display_id"))
            elif mtype == "update_display_data":
                display_id = (content.get("transient") or {}).get("display_id")
                if display_id:
                    send({"type": "update", "display_id": display_id, "output": {
                        "output_type": "display_data", "data": content["data"],
                        "metadata": content.get("metadata", {})}})
            elif mtype == "error":
                self._output(rid, {"output_type": "error", "ename": content["ename"],
                                   "evalue": content["evalue"],
                                   "traceback": content["traceback"]})
            elif mtype == "clear_output":
                send({"type": "clear", "req": rid, "wait": bool(content.get("wait"))})

        reply = self._reply(kc, msg_id, 5) or {}
        status = reply.get("status", "ok")
        count = reply.get("execution_count", count)
        elapsed = time.monotonic() - started if started else None
        send({"type": "done", "req": rid, "status": status, "execution_count": count,
              "elapsed": elapsed})
        return status

    @staticmethod
    def _reply(client, msg_id, timeout):
        """Content of the shell reply to msg_id, or None after `timeout` seconds."""
        deadline = time.monotonic() + timeout
        while True:
            left = deadline - time.monotonic()
            if left <= 0:
                return None
            try:
                msg = client.get_shell_msg(timeout=left)
            except queue.Empty:
                return None
            if msg["parent_header"].get("msg_id") == msg_id:
                return msg["content"]

    @staticmethod
    def _output(rid, output, display_id=None):
        event = {"type": "output", "req": rid, "output": output}
        if display_id:
            event["display_id"] = display_id
        send(event)

    # -- questions (completion, hover, variables...) --------------------------

    def _answer(self):
        aux, aux_gen = None, None
        while True:
            req = self.asks.get()
            if aux is not None and aux_gen != self.conn_gen:
                aux.stop_channels()
                aux = None
            if aux is None and self.conn is not None and req.get("kind") not in ("kernels", "running"):
                aux, aux_gen = self._client(iopub=False, stdin=False, hb=False), self.conn_gen
            try:
                out = self._ask(aux, req)
            except Exception as e:  # noqa: BLE001
                out = {"error": f"{type(e).__name__}: {e}"}
            send({"type": "reply", "req": req["req"], **out})

    def _ask(self, aux, req):
        kind = req.get("kind")
        if kind == "kernels":
            return {"kernels": folio_kernels.available()}
        if kind == "running":
            return {"running": folio_kernels.running()}
        if aux is None:
            return {"error": "no kernel"}
        if kind == "complete":
            content = self._reply(aux, aux.complete(req["code"], req["cursor_pos"]), ASK_TIMEOUT)
            if not content or content.get("status") != "ok":
                return {"matches": []}
            types = content.get("metadata", {}).get("_jupyter_types_experimental") or []
            return {
                "matches": content.get("matches", []),
                "cursor_start": content.get("cursor_start"),
                "cursor_end": content.get("cursor_end"),
                "types": [t.get("type") for t in types] if len(types) == len(content.get("matches", [])) else [],
            }
        if kind == "inspect":
            content = self._reply(aux, aux.inspect(req["code"], req["cursor_pos"], detail_level=0), ASK_TIMEOUT)
            if not content or not content.get("found"):
                return {"found": False}
            return {"found": True, "text": content.get("data", {}).get("text/plain", "")}
        if kind == "expr":
            # evaluate an expression that returns a JSON string, without touching history
            msg_id = aux.execute("", silent=True, store_history=False,
                                 user_expressions={"r": req["expr"]}, allow_stdin=False)
            content = self._reply(aux, msg_id, req.get("timeout", 10))
            if content is None:
                return {"error": "the kernel is busy"}
            result = content.get("user_expressions", {}).get("r", {})
            if result.get("status") != "ok":
                return {"error": f"{result.get('ename')}: {result.get('evalue')}"}
            text = result.get("data", {}).get("text/plain", "''")
            return {"value": json.loads(ast.literal_eval(text))}
        return {"error": f"unknown question {kind!r}"}


def braille(req):
    try:
        import folio_braille

        out = folio_braille.from_png(req["png"], req.get("width", 80), req.get("max_height", 24))
    except Exception as e:  # noqa: BLE001 - a broken image shouldn't kill the bridge
        out = {"error": f"{type(e).__name__}: {e}"}
    send({"type": "braille", "req": req["req"], **out})


def main():
    bridge = Bridge()
    plots = ThreadPoolExecutor(max_workers=2)

    def on_term(*_):
        bridge.stop()
        sys.exit(0)

    signal.signal(signal.SIGTERM, on_term)
    signal.signal(signal.SIGHUP, on_term)

    for line in sys.stdin:
        try:
            req = json.loads(line)
        except json.JSONDecodeError:
            continue
        op = req.get("op")
        if op in ("start", "switch"):
            if op == "switch":
                bridge.stop()
            bridge.start(req.get("kernel") or "python3", req.get("cwd"), req.get("display"),
                         req.get("python"))
        elif op == "attach":
            bridge.stop()
            bridge.attach(req["connection_file"], req.get("display"), req.get("ssh"))
        elif op == "execute":
            bridge.jobs.put(req)
        elif op == "interrupt":
            bridge.interrupt()
        elif op == "restart":
            bridge.restart()
        elif op == "ask":
            bridge.asks.put(req)
        elif op == "braille":
            plots.submit(braille, req)
        elif op == "shutdown":
            break
    plots.shutdown(wait=False, cancel_futures=True)
    bridge.stop()


if __name__ == "__main__":
    main()

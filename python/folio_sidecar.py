"""folio sidecar: bridges Neovim (JSON lines over stdio) and a Jupyter kernel.

Requests (stdin), one JSON object per line:
    {"op": "start", "kernel": "python3", "cwd": "/path",
     "display": {"plot": {"width": 80, "max_height": 24}, "table": {"max_rows": 20, "max_cols": 30}}}
    {"op": "execute", "req": 1, "code": "print(1)"}
    {"op": "interrupt"} | {"op": "restart"} | {"op": "shutdown"}
    {"op": "braille", "req": "b1", "png": "<base64>", "width": 80, "max_height": 24}

Events (stdout), one JSON object per line:
    {"type": "status", "state": "starting|idle|busy|restarting|dead"}
    {"type": "output", "req": 1, "output": {...nbformat output...}}
    {"type": "clear", "req": 1}
    {"type": "done", "req": 1, "status": "ok|error|aborted", "execution_count": 3}
    {"type": "braille", "req": "b1", "segments": [[[text, color], ...], ...]} | {..., "error": "..."}
    {"type": "fatal", "message": "..."}

The process can run without a kernel: "braille" works before (or without) "start".
"""

import json
import os
import queue
import signal
import sys
import threading
from concurrent.futures import ThreadPoolExecutor

_out_lock = threading.Lock()
HERE = os.path.dirname(os.path.abspath(__file__))


def send(obj):
    with _out_lock:
        sys.stdout.write(json.dumps(obj) + "\n")
        sys.stdout.flush()


try:
    from jupyter_client.manager import KernelManager
except ImportError:
    send({
        "type": "fatal",
        "message": f"jupyter_client is not installed for {sys.executable} "
                   "(pip install jupyter_client ipykernel)",
    })
    sys.exit(1)


class Bridge:
    def __init__(self):
        self.km = None
        self.kc = None
        self.jobs = queue.Queue()
        self.gen = 0  # bumped on restart so in-flight executions bail out
        self.state = None
        self.display = None  # options for folio_kernel.install(), None = off
        self.worker = threading.Thread(target=self._work, daemon=True)

    # -- kernel lifecycle ---------------------------------------------------

    def start(self, kernel, cwd, display=None):
        self.display = display
        self._status("starting")
        try:
            self.km = KernelManager(kernel_name=kernel)
            self.km.start_kernel(cwd=cwd)
            self.kc = self.km.client()
            self.kc.start_channels()
            self.kc.wait_for_ready(timeout=60)
        except Exception as e:  # noqa: BLE001 - report anything to the editor
            send({"type": "fatal", "message": f"could not start kernel '{kernel}': {e}"})
            return
        self.worker.start()
        self._install()
        self._status("idle")

    def interrupt(self):
        if self.km:
            self.km.interrupt_kernel()

    def restart(self):
        if not self.km:
            return
        self.gen += 1
        self._drain()
        self._status("restarting")
        self.km.restart_kernel(now=True)
        self.kc.wait_for_ready(timeout=60)
        self._install()
        self._status("idle")

    def shutdown(self):
        if self.km:
            try:
                self.kc.stop_channels()
                self.km.shutdown_kernel(now=True)
            except Exception:  # noqa: BLE001
                pass
            self.km = None

    def _install(self):
        """Teach a Python kernel the extra outputs (braille figures, tables)."""
        if not self.display or self.km.kernel_spec.language.lower() != "python":
            return
        code = "\n".join([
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
        self.jobs.put({"req": None, "code": code, "internal": True})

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
            send({"type": "done", "req": req["req"], "status": "aborted"})

    def _work(self):
        while True:
            req = self.jobs.get()
            if req is None:
                return
            status = self._execute(req)
            if status != "ok":
                self._drain()

    def _execute(self, req):
        kc, gen, rid = self.kc, self.gen, req["req"]
        if req.get("internal"):
            msg_id = kc.execute(req["code"], silent=True, store_history=False, allow_stdin=False)
            self._wait_reply(kc, msg_id)
            return "ok"
        msg_id = kc.execute(req["code"], allow_stdin=False, stop_on_error=True)
        count = None
        while True:
            if self.gen != gen:
                send({"type": "done", "req": rid, "status": "aborted"})
                return "aborted"
            try:
                msg = kc.get_iopub_msg(timeout=0.1)
            except queue.Empty:
                if not self.km.is_alive():
                    self._status("dead")
                    send({"type": "done", "req": rid, "status": "aborted"})
                    return "aborted"
                continue

            mtype, content = msg["msg_type"], msg["content"]
            if mtype == "status":
                self._status(content["execution_state"])
            if msg["parent_header"].get("msg_id") != msg_id:
                continue

            if mtype == "status" and content["execution_state"] == "idle":
                break
            elif mtype == "execute_input":
                count = content.get("execution_count")
            elif mtype == "stream":
                self._output(rid, {"output_type": "stream", "name": content["name"],
                                   "text": content["text"]})
            elif mtype in ("execute_result", "display_data"):
                out = {"output_type": mtype, "data": content["data"],
                       "metadata": content.get("metadata", {})}
                if mtype == "execute_result":
                    out["execution_count"] = content.get("execution_count")
                self._output(rid, out)
            elif mtype == "error":
                self._output(rid, {"output_type": "error", "ename": content["ename"],
                                   "evalue": content["evalue"],
                                   "traceback": content["traceback"]})
            elif mtype == "clear_output":
                send({"type": "clear", "req": rid})

        status = "ok"
        try:
            while True:
                reply = kc.get_shell_msg(timeout=5)
                if reply["parent_header"].get("msg_id") == msg_id:
                    status = reply["content"].get("status", "ok")
                    count = reply["content"].get("execution_count", count)
                    break
        except queue.Empty:
            pass
        send({"type": "done", "req": rid, "status": status, "execution_count": count})
        return status

    @staticmethod
    def _wait_reply(kc, msg_id):
        try:
            while kc.get_shell_msg(timeout=30)["parent_header"].get("msg_id") != msg_id:
                pass
        except queue.Empty:
            pass

    @staticmethod
    def _output(rid, output):
        send({"type": "output", "req": rid, "output": output})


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
        bridge.shutdown()
        sys.exit(0)

    signal.signal(signal.SIGTERM, on_term)
    signal.signal(signal.SIGHUP, on_term)

    for line in sys.stdin:
        try:
            req = json.loads(line)
        except json.JSONDecodeError:
            continue
        op = req.get("op")
        if op == "start":
            bridge.start(req.get("kernel") or "python3", req.get("cwd"), req.get("display"))
        elif op == "execute":
            bridge.jobs.put(req)
        elif op == "interrupt":
            bridge.interrupt()
        elif op == "restart":
            bridge.restart()
        elif op == "braille":
            plots.submit(braille, req)
        elif op == "shutdown":
            break
    plots.shutdown(wait=False, cancel_futures=True)
    bridge.shutdown()


if __name__ == "__main__":
    main()

"""Drives python/folio_sidecar.py over its JSON protocol, like the editor does.

    .venv/bin/python tests/test_sidecar.py
"""

import json
import os
import queue
import subprocess
import sys
import threading
import time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SIDECAR = os.path.join(ROOT, "python", "folio_sidecar.py")
DISPLAY = {"plot": {"width": 60, "max_height": 16}, "table": {"max_rows": 10, "max_cols": 6}}


class Sidecar:
    def __init__(self, env=None):
        self.proc = subprocess.Popen([sys.executable, "-u", SIDECAR], stdin=subprocess.PIPE,
                                     stdout=subprocess.PIPE, text=True, env=env)
        self.events = queue.Queue()
        self.n = 0
        threading.Thread(target=self._read, daemon=True).start()

    def _read(self):
        for line in self.proc.stdout:
            self.events.put(json.loads(line))

    def send(self, **msg):
        self.proc.stdin.write(json.dumps(msg) + "\n")
        self.proc.stdin.flush()

    def wait(self, pred, timeout=60):
        deadline = time.monotonic() + timeout
        seen = []
        while time.monotonic() < deadline:
            try:
                ev = self.events.get(timeout=0.2)
            except queue.Empty:
                continue
            seen.append(ev)
            if pred(ev):
                return ev, seen
        raise TimeoutError(f"no matching event; saw {seen[-5:]}")

    def run(self, code):
        """Execute code; returns (outputs, done event, all events)."""
        self.n += 1
        req = self.n
        self.send(op="execute", req=req, code=code)
        done, seen = self.wait(lambda e: e.get("type") == "done" and e.get("req") == req)
        return [e for e in seen if e.get("req") == req and e["type"] == "output"], done, seen

    def ask(self, kind, **params):
        self.n += 1
        rid = f"r{self.n}"
        self.send(op="ask", req=rid, kind=kind, **params)
        reply, _ = self.wait(lambda e: e.get("type") == "reply" and e.get("req") == rid)
        return reply

    def complete(self, code, pos, tries=3):
        """Completion, asked again if it times out (a fresh connection, a slow CI box)."""
        for _ in range(tries):
            r = self.ask("complete", code=code, cursor_pos=pos)
            if r.get("matches"):
                return r
        return r

    def close(self):
        self.send(op="shutdown")
        self.proc.stdin.close()
        self.proc.wait(timeout=15)


def test_all():
    sc = Sidecar()
    try:
        assert "kernels" in sc.ask("kernels"), "kernel list works before a kernel starts"

        sc.send(op="start", kernel="python3", cwd=ROOT, display=DISPLAY)
        sc.wait(lambda e: e.get("type") == "status" and e.get("state") == "idle")

        # timing + started event
        _, done, seen = sc.run("import time; time.sleep(0.3)")
        assert any(e["type"] == "started" for e in seen), "started event"
        assert done["elapsed"] and 0.25 < done["elapsed"] < 5, done

        # completion knows the runtime object
        sc.run("import pandas as pd\ndf = pd.DataFrame({'alpha': [1, 2], 'beta': [3.5, 4.5]})")
        r = sc.complete("df.alp", 6)
        assert "alpha" in r["matches"] and r["cursor_start"] == 3, r
        r = sc.ask("complete", code="df['", cursor_pos=4)
        assert any("alpha" in m for m in r["matches"]), r

        # hover / inspect
        r = sc.ask("inspect", code="df", cursor_pos=2)
        assert r["found"] and "DataFrame" in r["text"], r

        # variables
        sc.run("import numpy as np\nbig = np.arange(1000, dtype='float32').reshape(10, 100)\nname = 'folio'")
        r = sc.ask("expr", expr="__import__('folio_kernel')._vars()")
        names = {v["name"]: v for v in r["value"]}
        assert {"df", "big", "name"} <= set(names), names.keys()
        assert names["big"]["shape"] == "10 × 100" and names["big"]["dtype"] == "float32", names["big"]
        assert names["df"]["viewable"] and not names["name"]["viewable"]
        assert "np" not in names and "pd" not in names, "modules are hidden"

        # paging, sorting, filtering
        sc.run("tall = pd.DataFrame({'x': range(1000), 'y': [i % 7 for i in range(1000)]})")
        page = sc.ask("expr", expr="__import__('folio_kernel')._page('tall', 990, 50)")["value"]
        assert page["shape"] == [1000, 2] and len(page["rows"]) == 10 and page["rows"][0]["index"] == "990", page
        page = sc.ask("expr", expr="__import__('folio_kernel')._page('tall', 0, 3, 'x', False)")["value"]
        assert page["rows"][0]["cells"][0] == "999", page["rows"][0]
        page = sc.ask("expr", expr="__import__('folio_kernel')._page('tall', 0, 5, None, True, 'y == 3')")["value"]
        assert page["shape"][0] == 143, page["shape"]
        r = sc.ask("expr", expr="__import__('folio_kernel')._page('name')")
        assert "error" in r, r

        # array summary for big arrays, normal repr for small ones
        outs, _, _ = sc.run("big")
        data = outs[0]["output"]["data"]
        arr = json.loads(data["text/x-folio-array"])
        assert arr["shape"] == [10, 100] and arr["stats"]["max"] == 999.0, arr
        outs, _, _ = sc.run("np.arange(5)")
        assert "text/x-folio-array" not in outs[0]["output"]["data"]

        # live outputs: display handles update in place, clear_output(wait=True)
        _, _, seen = sc.run(
            "from IPython.display import display, clear_output\n"
            "h = display('step 0', display_id=True)\n"
            "h.update('step 1')\n"
            "clear_output(wait=True)\n"
            "print('after clear')")
        out = next(e for e in seen if e["type"] == "output" and e.get("display_id"))
        upd = next(e for e in seen if e["type"] == "update")
        assert upd["display_id"] == out["display_id"] and "step 1" in upd["output"]["data"]["text/plain"]
        assert any(e["type"] == "clear" and e["wait"] for e in seen)

        # tqdm.auto prints a text bar instead of an ipywidget
        outs, _, _ = sc.run("from tqdm.auto import tqdm\nfor _ in tqdm(range(3)): pass")
        text = "".join(o["output"].get("text", "") for o in outs)
        assert "100%" in text, outs

        # polars frames are tables too (head + tail when long)
        outs, _, _ = sc.run("import polars as pl\npl.DataFrame({'a': list(range(100))})")
        t = json.loads(outs[0]["output"]["data"]["text/x-folio-table"])
        assert t["shape"] == [100, 1] and any(r["skip"] for r in t["rows"]), t["shape"]

        # attach a second sidecar to the same kernel by its connection file
        cf = sc.ask("expr", expr="__import__('json').dumps(__import__('ipykernel').get_connection_file())")["value"]
        other = Sidecar()
        try:
            other.send(op="attach", connection_file=cf, display=DISPLAY)
            other.wait(lambda e: e.get("type") == "status" and e.get("state") == "idle")
            outs, _, _ = other.run("print(name)")
            assert outs[0]["output"]["text"] == "folio\n", "attached client sees the same namespace"
            other.send(op="restart")
            other.wait(lambda e: e.get("type") == "notice")
        finally:
            other.close()

        # ...and "over ssh": tests/fake_ssh stands in for scp + ssh -L (real port forwarding,
        # through a local relay), so everything but the ssh binary itself is exercised
        fake = os.path.join(ROOT, "tests", "fake_ssh")
        remote = Sidecar(env=dict(os.environ, PATH=fake + os.pathsep + os.environ["PATH"]))
        try:
            remote.send(op="attach", connection_file=cf, ssh="gpu-box", display=DISPLAY)
            remote.wait(lambda e: e.get("type") == "status" and e.get("state") == "idle")
            outs, _, _ = remote.run("print(name, 'via ssh')")
            assert outs[0]["output"]["text"] == "folio via ssh\n", outs
            r = remote.complete("na", 2)
            assert "name" in r["matches"], r
        finally:
            remote.close()

        # the first sidecar still works after the others detached
        outs, _, _ = sc.run("print(1 + 1)")
        assert outs[0]["output"]["text"] == "2\n"

        # switch to the same python as an "env" kernel
        sc.send(op="switch", kernel="python3", python=sys.executable, cwd=ROOT, display=DISPLAY)
        sc.wait(lambda e: e.get("type") == "status" and e.get("state") == "idle")
        outs, _, _ = sc.run("import sys; print(sys.executable)\nprint('name' in dir())")
        assert outs[0]["output"]["text"].split("\n")[1] == "False", "fresh kernel after switch"
    finally:
        sc.close()


if __name__ == "__main__":
    try:
        test_all()
        print("ok   sidecar protocol")
        print("ALL PASSED")
    except Exception as e:  # noqa: BLE001
        import traceback

        traceback.print_exc()
        print(f"FAIL sidecar protocol: {e!r}")
        sys.exit(1)

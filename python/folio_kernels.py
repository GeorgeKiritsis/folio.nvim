"""Finding kernels: installed kernelspecs, conda envs, running kernels, ssh tunnels.

Runs in the sidecar process (not in a kernel).
"""

import glob
import json
import os
import socket
import subprocess
import sys
import tempfile
import time

PORTS = ("shell_port", "iopub_port", "stdin_port", "control_port", "hb_port")


def _env_python(prefix):
    python = os.path.join(prefix, "python.exe" if sys.platform == "win32" else "bin/python")
    return python if os.path.exists(python) else None


def _has_ipykernel(prefix):
    pattern = "Lib/site-packages/ipykernel" if sys.platform == "win32" else "lib/python*/site-packages/ipykernel"
    return bool(glob.glob(os.path.join(prefix, pattern)))


def conda_envs():
    """Prefixes of conda envs, from ~/.conda/environments.txt (no conda call needed)."""
    prefixes = []
    path = os.path.expanduser("~/.conda/environments.txt")
    if os.path.exists(path):
        with open(path, encoding="utf-8") as f:
            prefixes = [line.strip() for line in f if line.strip()]
    for var in ("CONDA_PREFIX", "CONDA_ROOT"):
        if os.environ.get(var):
            prefixes.append(os.environ[var])
    seen, out = set(), []
    for p in prefixes:
        p = os.path.realpath(p)
        if p not in seen and os.path.isdir(p):
            seen.add(p)
            out.append(p)
    return out


def available():
    """Kernels to choose from: [{label, kernel, python}]; python is set for conda envs."""
    from jupyter_client.kernelspec import KernelSpecManager

    out = []
    for name, info in sorted(KernelSpecManager().get_all_specs().items()):
        spec = info.get("spec", {})
        out.append({
            "label": f"{spec.get('display_name', name)}  ({name})",
            "kernel": name,
            "language": spec.get("language", ""),
            "python": None,
        })
    for prefix in conda_envs():
        python = _env_python(prefix)
        if python and _has_ipykernel(prefix):
            out.append({
                "label": f"{os.path.basename(prefix) or prefix}  (conda: {prefix})",
                "kernel": "python3",
                "language": "python",
                "python": python,
            })
    venv = os.environ.get("VIRTUAL_ENV")
    if venv and _env_python(venv) and _has_ipykernel(venv):
        out.append({"label": f"{os.path.basename(venv)}  (venv: {venv})", "kernel": "python3",
                    "language": "python", "python": _env_python(venv)})
    return out


def spec_for_python(python):
    """A kernelspec manager with one temporary spec that runs ipykernel with `python`.

    Nothing is installed: the spec lives in a temp dir for this process.
    """
    from jupyter_client.kernelspec import KernelSpecManager

    root = tempfile.mkdtemp(prefix="folio-kernels-")
    name = "folio-env"
    os.makedirs(os.path.join(root, name))
    with open(os.path.join(root, name, "kernel.json"), "w", encoding="utf-8") as f:
        json.dump({
            "argv": [python, "-m", "ipykernel_launcher", "-f", "{connection_file}"],
            "display_name": python,
            "language": "python",
        }, f)
    return KernelSpecManager(kernel_dirs=[root]), name


def running():
    """Connection files of kernels running on this machine, newest first."""
    from jupyter_core.paths import jupyter_runtime_dir

    files = glob.glob(os.path.join(jupyter_runtime_dir(), "kernel-*.json"))
    files.sort(key=os.path.getmtime, reverse=True)
    now = time.time()
    return [{"path": f, "age": now - os.path.getmtime(f)} for f in files]


def _free_port():
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


def tunnel(host, remote_file, timeout=20):
    """Copy a remote connection file and forward its ports over ssh.

    Returns (local connection file, ssh process). Uses the user's own ssh config/keys;
    there is no password prompt (stdin is closed), so key-based login is required.
    """
    local_dir = tempfile.mkdtemp(prefix="folio-remote-")
    local_file = os.path.join(local_dir, os.path.basename(remote_file))
    subprocess.run(["scp", "-q", "-o", "BatchMode=yes", f"{host}:{remote_file}", local_file],
                   check=True, stdin=subprocess.DEVNULL, timeout=timeout)
    with open(local_file, encoding="utf-8") as f:
        info = json.load(f)

    remote_ip = info.get("ip") or "127.0.0.1"
    if remote_ip in ("0.0.0.0", "*"):
        remote_ip = "127.0.0.1"
    forwards = {key: _free_port() for key in PORTS}
    cmd = ["ssh", "-N", "-o", "BatchMode=yes", "-o", "ExitOnForwardFailure=yes"]
    for key, local_port in forwards.items():
        cmd += ["-L", f"127.0.0.1:{local_port}:{remote_ip}:{info[key]}"]
    cmd.append(host)
    proc = subprocess.Popen(cmd, stdin=subprocess.DEVNULL, stderr=subprocess.PIPE)

    deadline = time.monotonic() + timeout
    while True:
        if proc.poll() is not None:
            raise RuntimeError("ssh: " + proc.stderr.read().decode(errors="replace").strip())
        try:
            socket.create_connection(("127.0.0.1", forwards["shell_port"]), timeout=0.5).close()
            break
        except OSError:
            if time.monotonic() > deadline:
                proc.terminate()
                raise RuntimeError(f"ssh tunnel to {host} didn't come up")
            time.sleep(0.2)

    info.update(forwards)
    info["ip"] = "127.0.0.1"
    with open(local_file, "w", encoding="utf-8") as f:
        json.dump(info, f)
    return local_file, proc
